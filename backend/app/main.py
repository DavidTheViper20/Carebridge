from __future__ import annotations

import json
import logging
import asyncio
import imaplib
from datetime import datetime, timezone
from email import message_from_bytes, policy
from email.utils import parsedate_to_datetime
from typing import Any, Dict, List, Optional

import httpx

from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request
from fastapi.responses import HTMLResponse, JSONResponse
from pydantic import ValidationError

from app.config import Settings, get_settings
from app.email_oauth import OAuthStateStore, build_oauth_url
from app.email_worker import EmailMonitorWorker
from app.models import (
    AssistantChatRequest,
    AssistantChatResponse,
    EmailConnectionStatus,
    EmailImapConnectRequest,
    EmailImapConnectResponse,
    EmailIngressPayload,
    EmailOAuthStartResponse,
    EmailProvider,
    InboundPayload,
    InboundSource,
)
from app.security import redact_pii, verify_hmac_signature
from app.store import InMemoryStore

logger = logging.getLogger("carebridge")
logging.basicConfig(level=logging.INFO)


def _extract_text(value: Any) -> str:
    if value is None:
        return ""
    if isinstance(value, str):
        return value.strip()
    if isinstance(value, (int, float, bool)):
        return str(value)
    if isinstance(value, list):
        parts = [_extract_text(item) for item in value]
        return " ".join(part for part in parts if part).strip()
    if isinstance(value, dict):
        for key in ("content", "text", "body", "message", "value"):
            text = _extract_text(value.get(key))
            if text:
                return text
    return ""


def _normalize_imessage_payload(data: Dict[str, Any]) -> Dict[str, Any]:
    shortcut_input = data.get("shortcut_input") or data.get("shortcutInput") or data.get("input")

    sender = _extract_text(data.get("sender")) or _extract_text(data.get("from")) or _extract_text(data.get("sender_name"))
    if not sender:
        sender = "Unknown Sender"

    timestamp = (
        _extract_text(data.get("timestamp"))
        or _extract_text(data.get("date"))
        or _extract_text(data.get("received_at"))
        or datetime.now(tz=timezone.utc).isoformat()
    )

    message_body = (
        _extract_text(data.get("message_body"))
        or _extract_text(data.get("body"))
        or _extract_text(data.get("messageText"))
        or _extract_text(data.get("message_text"))
        or _extract_text(data.get("text"))
        or _extract_text(shortcut_input)
    )

    source = _extract_text(data.get("source")) or "imessage_shortcut"
    device_id = _extract_text(data.get("device_id")) or _extract_text(data.get("deviceId")) or _extract_text(data.get("device"))

    return {
        "sender": sender,
        "timestamp": timestamp,
        "message_body": message_body,
        "source": source,
        "device_id": device_id,
    }


def _parse_imessage_payload(raw_body: bytes) -> InboundPayload:
    try:
        payload = InboundPayload.model_validate_json(raw_body)
        if payload.message_body.strip():
            return payload
    except ValidationError:
        pass

    try:
        data = json.loads(raw_body.decode("utf-8"))
    except Exception as exc:  # pragma: no cover - defensive
        raise HTTPException(status_code=422, detail=f"invalid JSON payload: {exc}") from exc

    try:
        normalized = _normalize_imessage_payload(data if isinstance(data, dict) else {})
        return InboundPayload.model_validate(normalized)
    except ValidationError as exc:
        raise HTTPException(status_code=422, detail=exc.errors()) from exc


def require_valid_signature(raw_body: bytes, signature_header: Optional[str], settings: Settings) -> None:
    if not signature_header and (settings.allow_unsigned_webhooks_dev or settings.env != "production"):
        logger.warning("unsigned webhook accepted in dev mode")
        return
    if not verify_hmac_signature(raw_body, signature_header, settings.webhook_hmac_secret):
        raise HTTPException(status_code=401, detail="invalid signature")


def _extract_plain_text_from_email(msg) -> str:
    if msg.is_multipart():
        for part in msg.walk():
            content_type = part.get_content_type()
            content_disposition = (part.get("Content-Disposition") or "").lower()
            if content_type == "text/plain" and "attachment" not in content_disposition:
                payload = part.get_payload(decode=True) or b""
                charset = part.get_content_charset() or "utf-8"
                return payload.decode(charset, errors="ignore").strip()
        return ""
    payload = msg.get_payload(decode=True) or b""
    charset = msg.get_content_charset() or "utf-8"
    return payload.decode(charset, errors="ignore").strip()


def _pull_imap_once(store: InMemoryStore, cfg: Dict[str, Any]) -> int:
    pulled = 0
    host = cfg["host"]
    port = int(cfg.get("port", 993))
    username = cfg["email"]
    password = cfg["password"]
    mailbox = cfg.get("mailbox") or "INBOX"
    device_id = cfg["device_id"]

    with imaplib.IMAP4_SSL(host, port) as client:
        client.login(username, password)
        client.select(mailbox)
        status, data = client.search(None, "UNSEEN")
        if status != "OK":
            return 0

        uid_list = (data[0] or b"").split()
        for uid_bytes in uid_list:
            status, message_data = client.fetch(uid_bytes, "(RFC822)")
            if status != "OK" or not message_data:
                continue

            raw = message_data[0][1]
            if not raw:
                continue

            email_msg = message_from_bytes(raw, policy=policy.default)
            sender = (email_msg.get("From") or username).strip()
            subject = (email_msg.get("Subject") or "").strip()
            body = _extract_plain_text_from_email(email_msg) or subject
            message_date = email_msg.get("Date")

            if message_date:
                try:
                    timestamp = parsedate_to_datetime(message_date)
                    if timestamp.tzinfo is None:
                        timestamp = timestamp.replace(tzinfo=timezone.utc)
                except Exception:
                    timestamp = datetime.now(tz=timezone.utc)
            else:
                timestamp = datetime.now(tz=timezone.utc)

            store.ingest(
                InboundPayload(
                    sender=sender,
                    timestamp=timestamp,
                    message_body=body,
                    source=InboundSource.email_imap,
                    device_id=device_id,
                ),
                subject=subject,
            )
            pulled += 1

    return pulled


async def _exchange_outlook_code(settings: Settings, code: str) -> Dict[str, Any]:
    if not settings.outlook_client_id or not settings.outlook_client_secret:
        raise HTTPException(status_code=500, detail="Outlook OAuth credentials are not configured")

    token_url = "https://login.microsoftonline.com/consumers/oauth2/v2.0/token"
    data = {
        "client_id": settings.outlook_client_id,
        "client_secret": settings.outlook_client_secret,
        "grant_type": "authorization_code",
        "code": code,
        "redirect_uri": settings.outlook_redirect_uri,
        "scope": "openid email profile offline_access User.Read Mail.Read",
    }
    async with httpx.AsyncClient(timeout=30) as client:
        resp = await client.post(token_url, data=data)
        if resp.status_code >= 400:
            raise HTTPException(status_code=400, detail=f"Outlook token exchange failed: {resp.text}")
        return resp.json()


async def _refresh_outlook_token(settings: Settings, refresh_token: str) -> Dict[str, Any]:
    token_url = "https://login.microsoftonline.com/consumers/oauth2/v2.0/token"
    data = {
        "client_id": settings.outlook_client_id,
        "client_secret": settings.outlook_client_secret,
        "grant_type": "refresh_token",
        "refresh_token": refresh_token,
        "redirect_uri": settings.outlook_redirect_uri,
        "scope": "openid email profile offline_access User.Read Mail.Read",
    }
    async with httpx.AsyncClient(timeout=30) as client:
        resp = await client.post(token_url, data=data)
        if resp.status_code >= 400:
            raise HTTPException(status_code=400, detail=f"Outlook token refresh failed: {resp.text}")
        return resp.json()


async def _pull_outlook_graph_once(
    store: InMemoryStore,
    settings: Settings,
    device_id: str,
    email: str,
    token_state: Dict[str, Any],
) -> int:
    access_token = token_state.get("access_token")
    refresh_token = token_state.get("refresh_token")
    if not access_token:
        raise HTTPException(status_code=400, detail="missing Outlook access token")

    url = "https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages"
    params = {
        "$top": "15",
        "$filter": "isRead eq false",
        "$orderby": "receivedDateTime desc",
        "$select": "subject,from,receivedDateTime,bodyPreview",
    }

    async with httpx.AsyncClient(timeout=30) as client:
        resp = await client.get(url, params=params, headers={"Authorization": f"Bearer {access_token}"})

        if resp.status_code == 401 and refresh_token:
            refreshed = await _refresh_outlook_token(settings, refresh_token)
            token_state["access_token"] = refreshed.get("access_token")
            token_state["refresh_token"] = refreshed.get("refresh_token", refresh_token)
            access_token = token_state.get("access_token")
            resp = await client.get(url, params=params, headers={"Authorization": f"Bearer {access_token}"})

        if resp.status_code >= 400:
            raise HTTPException(status_code=400, detail=f"Outlook inbox pull failed: {resp.text}")

        payload = resp.json()
        items = payload.get("value") or []

    pulled = 0
    for item in items:
        sender_obj = item.get("from") or {}
        sender_email = ((sender_obj.get("emailAddress") or {}).get("address") or email).strip()
        subject = (item.get("subject") or "").strip()
        body_preview = (item.get("bodyPreview") or "").strip()
        received_at = item.get("receivedDateTime")

        if received_at:
            try:
                timestamp = datetime.fromisoformat(received_at.replace("Z", "+00:00"))
            except Exception:
                timestamp = datetime.now(tz=timezone.utc)
        else:
            timestamp = datetime.now(tz=timezone.utc)

        body = body_preview or subject
        store.ingest(
            InboundPayload(
                sender=sender_email,
                timestamp=timestamp,
                message_body=body,
                source=InboundSource.email_webhook,
                device_id=device_id,
            ),
            subject=subject,
        )
        pulled += 1

    return pulled


def create_app(settings: Optional[Settings] = None) -> FastAPI:
    settings = settings or get_settings()
    store = InMemoryStore(settings)
    worker = EmailMonitorWorker(store=store, settings=settings, poll_seconds=settings.email_poll_seconds)
    oauth_states = OAuthStateStore()
    worker_task: Optional[asyncio.Task] = None

    app = FastAPI(title=settings.app_name, version="0.1.0")
    app.state.store = store
    app.state.worker = worker
    app.state.settings = settings
    imap_credentials: Dict[str, Dict[str, Any]] = {}
    oauth_tokens: Dict[str, Dict[str, Any]] = {}

    async def generate_assistant_reply(payload: AssistantChatRequest) -> AssistantChatResponse:
        if not settings.openai_api_key:
            fallback = (
                "I’m your CareBridge assistant. I can help with appointments and document planning, "
                "but ChatGPT isn’t connected yet. Add OPENAI_API_KEY in backend/.env."
            )
            return AssistantChatResponse(reply=fallback, model="offline-fallback")

        system_prompt = settings.assistant_system_prompt
        messages: List[Dict[str, str]] = [{"role": "system", "content": system_prompt}]
        for ctx in payload.context[-8:]:
            if ctx.strip():
                messages.append({"role": "user", "content": ctx.strip()})
        messages.append({"role": "user", "content": payload.message})

        headers = {
            "Authorization": f"Bearer {settings.openai_api_key}",
            "Content-Type": "application/json",
        }
        body = {
            "model": settings.openai_model,
            "messages": messages,
            "temperature": 0.2,
        }

        async with httpx.AsyncClient(timeout=45) as client:
            resp = await client.post("https://api.openai.com/v1/chat/completions", headers=headers, json=body)
            if resp.status_code >= 400:
                detail = f"assistant API error {resp.status_code}"
                raise HTTPException(status_code=502, detail=detail)
            data = resp.json()

        try:
            text = data["choices"][0]["message"]["content"].strip()
        except Exception:
            raise HTTPException(status_code=502, detail="assistant response parse error")

        return AssistantChatResponse(reply=text, model=settings.openai_model)

    @app.on_event("startup")
    async def _startup() -> None:
        nonlocal worker_task
        if settings.email_poll_enabled:
            worker_task = asyncio.create_task(worker.run_forever())

    @app.on_event("shutdown")
    async def _shutdown() -> None:
        nonlocal worker_task
        worker.stop()
        if worker_task:
            worker_task.cancel()
            try:
                await worker_task
            except asyncio.CancelledError:
                pass
            worker_task = None

    @app.get("/health")
    async def healthcheck() -> dict[str, str]:
        return {"status": "ok", "service": settings.app_name}

    @app.post("/webhook/imessage")
    async def imessage_webhook(
        request: Request,
        x_carebridge_signature: Optional[str] = Header(default=None),
    ) -> JSONResponse:
        raw_body = await request.body()
        require_valid_signature(raw_body, x_carebridge_signature, settings)
        payload = _parse_imessage_payload(raw_body)

        logger.info("imessage webhook accepted sender=%s", redact_pii(payload.sender))
        result = store.ingest(payload)
        return JSONResponse(result.model_dump(mode="json"))

    @app.post("/webhook/test-callback")
    async def test_callback(
        request: Request,
        payload: InboundPayload,
        x_carebridge_signature: Optional[str] = Header(default=None),
    ) -> JSONResponse:
        raw_body = await request.body()
        require_valid_signature(raw_body, x_carebridge_signature, settings)
        if payload.source != InboundSource.test_callback:
            raise HTTPException(status_code=400, detail="source must be test_callback")

        result = store.ingest(payload)
        return JSONResponse(result.model_dump(mode="json"))

    @app.post("/email/ingest")
    async def email_ingest(
        request: Request,
        payload: EmailIngressPayload,
        x_carebridge_signature: Optional[str] = Header(default=None),
    ) -> JSONResponse:
        raw_body = await request.body()
        require_valid_signature(raw_body, x_carebridge_signature, settings)

        inbound = InboundPayload(
            sender=payload.sender,
            timestamp=payload.timestamp,
            message_body=payload.body,
            source=payload.source,
            device_id=payload.device_id,
        )
        logger.info("email ingest accepted sender=%s", redact_pii(payload.sender))
        result = store.ingest(inbound, subject=payload.subject)
        return JSONResponse(result.model_dump(mode="json"))

    @app.post("/email/simulate")
    async def email_simulate(payload: EmailIngressPayload) -> JSONResponse:
        inbound = InboundPayload(
            sender=payload.sender,
            timestamp=payload.timestamp,
            message_body=payload.body,
            source=payload.source,
            device_id=payload.device_id,
        )
        result = store.ingest(inbound, subject=payload.subject)
        return JSONResponse(result.model_dump(mode="json"))

    @app.get("/email/oauth/start")
    async def email_oauth_start(
        request: Request,
        provider: EmailProvider = Query(...),
        device_id: str = Query(...),
        email: str = Query(...),
    ) -> JSONResponse:
        pending = oauth_states.create(device_id=device_id, email=email, provider=provider)
        auth_url, dev_mode = build_oauth_url(
            settings=settings,
            pending=pending,
            public_base_url=str(request.base_url).rstrip("/"),
        )
        store.mark_email_pending(device_id=device_id, email=email, provider=provider)
        payload = EmailOAuthStartResponse(
            provider=provider,
            auth_url=auth_url,
            state=pending.state,
            dev_mode=dev_mode,
        )
        return JSONResponse(payload.model_dump(mode="json"))

    @app.get("/email/oauth/callback")
    async def email_oauth_callback(
        state: str = Query(...),
        code: Optional[str] = Query(default=None),
        error: Optional[str] = Query(default=None),
    ) -> HTMLResponse:
        pending = oauth_states.consume(state)
        if pending is None:
            raise HTTPException(status_code=400, detail="invalid or expired oauth state")

        if error:
            store.mark_email_error(
                device_id=pending.device_id,
                email=pending.email,
                provider=pending.provider,
                error=error,
            )
            return HTMLResponse(
                "<h2>CareBridge Email Connection Failed</h2><p>Please return to the app and try again.</p>",
                status_code=400,
            )

        if not code:
            store.mark_email_error(
                device_id=pending.device_id,
                email=pending.email,
                provider=pending.provider,
                error="missing authorization code",
            )
            raise HTTPException(status_code=400, detail="missing authorization code")

        if pending.provider != EmailProvider.outlook:
            store.mark_email_error(
                device_id=pending.device_id,
                email=pending.email,
                provider=pending.provider,
                error="Only Outlook OAuth is implemented in this build",
            )
            return HTMLResponse(
                "<h2>Provider Not Supported</h2><p>Please use Outlook sign-in in this build.</p>",
                status_code=400,
            )

        token_payload = await _exchange_outlook_code(settings, code)
        oauth_tokens[pending.device_id] = {
            "access_token": token_payload.get("access_token"),
            "refresh_token": token_payload.get("refresh_token"),
            "provider": "outlook",
            "email": pending.email,
        }
        store.mark_email_connected(device_id=pending.device_id, email=pending.email, provider=pending.provider)
        return HTMLResponse(
            "<h2>CareBridge Outlook Connected</h2><p>You can return to the app and tap \"I Approved Outlook Access\".</p>"
        )

    @app.get("/email/oauth/dev-complete")
    async def email_oauth_dev_complete(state: str = Query(...)) -> HTMLResponse:
        pending = oauth_states.consume(state)
        if pending is None:
            raise HTTPException(status_code=400, detail="invalid or expired oauth state")
        store.mark_email_connected(device_id=pending.device_id, email=pending.email, provider=pending.provider)
        return HTMLResponse(
            "<h2>CareBridge Email Connected (Dev Mode)</h2><p>Return to app and tap \"I Approved Email Access\".</p>"
        )

    @app.post("/email/connect-imap")
    async def email_connect_imap(payload: EmailImapConnectRequest) -> JSONResponse:
        provider = EmailProvider.outlook if "outlook" in payload.email.lower() or "hotmail" in payload.email.lower() else EmailProvider.gmail
        cfg = {
            "device_id": payload.device_id,
            "email": payload.email,
            "host": payload.host,
            "port": payload.port,
            "password": payload.password,
            "mailbox": payload.mailbox,
        }
        try:
            pulled = _pull_imap_once(store, cfg)
        except Exception as exc:
            store.mark_email_error(
                device_id=payload.device_id,
                email=payload.email,
                provider=provider,
                error=str(exc),
            )
            response = EmailImapConnectResponse(
                connected=False,
                pulled_messages=0,
                message=f"IMAP login failed: {exc}",
            )
            return JSONResponse(response.model_dump(mode="json"), status_code=400)

        imap_credentials[payload.device_id] = cfg
        store.mark_email_connected(device_id=payload.device_id, email=payload.email, provider=provider)
        response = EmailImapConnectResponse(
            connected=True,
            pulled_messages=pulled,
            message="Email connected and inbox pull completed",
        )
        return JSONResponse(response.model_dump(mode="json"))

    @app.post("/email/pull/{device_id}")
    async def email_pull(device_id: str) -> JSONResponse:
        cfg = imap_credentials.get(device_id)
        if cfg:
            try:
                pulled = _pull_imap_once(store, cfg)
                return JSONResponse(
                    EmailImapConnectResponse(connected=True, pulled_messages=pulled, message="Inbox pull complete").model_dump(mode="json")
                )
            except Exception as exc:
                store.mark_email_error(device_id=device_id, email=cfg.get("email"), provider=None, error=str(exc))
                return JSONResponse(
                    EmailImapConnectResponse(connected=False, pulled_messages=0, message=f"Inbox pull failed: {exc}").model_dump(mode="json"),
                    status_code=400,
                )

        token_state = oauth_tokens.get(device_id)
        if token_state:
            try:
                pulled = await _pull_outlook_graph_once(
                    store=store,
                    settings=settings,
                    device_id=device_id,
                    email=token_state.get("email") or "",
                    token_state=token_state,
                )
                return JSONResponse(
                    EmailImapConnectResponse(connected=True, pulled_messages=pulled, message="Outlook inbox pull complete").model_dump(mode="json")
                )
            except Exception as exc:
                store.mark_email_error(
                    device_id=device_id,
                    email=token_state.get("email"),
                    provider=EmailProvider.outlook,
                    error=str(exc),
                )
                return JSONResponse(
                    EmailImapConnectResponse(connected=False, pulled_messages=0, message=f"Outlook pull failed: {exc}").model_dump(mode="json"),
                    status_code=400,
                )

        return JSONResponse(
            EmailImapConnectResponse(connected=False, pulled_messages=0, message="No email connection for this device. Connect Outlook first.").model_dump(mode="json"),
            status_code=400,
        )

    @app.get("/email/status/{device_id}")
    async def email_status(device_id: str) -> JSONResponse:
        status: EmailConnectionStatus = store.email_status(device_id)
        return JSONResponse(status.model_dump(mode="json"))

    @app.get("/onboarding/connectivity/{device_id}")
    async def onboarding_status(device_id: str) -> JSONResponse:
        status = store.health(device_id)
        return JSONResponse(status.model_dump(mode="json"))

    @app.get("/feed")
    async def feed(device_id: Optional[str] = None) -> JSONResponse:
        return JSONResponse(store.get_feed(device_id=device_id))

    @app.post("/assistant/chat")
    async def assistant_chat(payload: AssistantChatRequest) -> JSONResponse:
        result = await generate_assistant_reply(payload)
        return JSONResponse(result.model_dump(mode="json"))

    @app.get("/debug/state")
    async def debug_state(_: Settings = Depends(get_settings)) -> JSONResponse:
        return JSONResponse(
            {
                "messages": len(store.messages),
                "tasks": len(store.tasks),
                "callbacks": {k: v.astimezone(timezone.utc).isoformat() for k, v in store.callbacks.items()},
                "email_connections": {k: v.model_dump(mode="json") for k, v in store.email_connections.items()},
            }
        )

    return app


app = create_app()
