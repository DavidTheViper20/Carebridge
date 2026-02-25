from __future__ import annotations

import asyncio
import imaplib
import logging
from email import message_from_bytes, policy
from email.message import Message
from email.utils import parsedate_to_datetime
from datetime import datetime, timezone

from app.config import Settings
from app.models import InboundPayload, InboundSource
from app.store import InMemoryStore

logger = logging.getLogger("carebridge.email_worker")


class EmailMonitorWorker:
    """
    IMAP polling worker.

    Uses one mailbox connection configured via environment variables.
    TODO: Replace with provider OAuth token exchange + per-user mailbox credentials.
    """

    def __init__(self, store: InMemoryStore, settings: Settings, poll_seconds: int = 300) -> None:
        self.store = store
        self.settings = settings
        self.poll_seconds = poll_seconds
        self.running = False
        self._seen_uids: set[str] = set()

    def _is_configured(self) -> bool:
        return bool(
            self.settings.email_poll_enabled
            and self.settings.email_imap_host
            and self.settings.email_imap_username
            and self.settings.email_imap_password
        )

    def _resolve_device_id(self) -> str:
        if self.settings.email_imap_device_id:
            return self.settings.email_imap_device_id
        with self.store.lock:
            if self.store.email_connections:
                return next(iter(self.store.email_connections.keys()))
            if self.store.callbacks:
                return next(iter(self.store.callbacks.keys()))
        return "email-imap-device"

    @staticmethod
    def _extract_plain_text(message: Message) -> str:
        if message.is_multipart():
            for part in message.walk():
                content_type = part.get_content_type()
                content_disposition = (part.get("Content-Disposition") or "").lower()
                if content_type == "text/plain" and "attachment" not in content_disposition:
                    payload = part.get_payload(decode=True) or b""
                    charset = part.get_content_charset() or "utf-8"
                    return payload.decode(charset, errors="ignore").strip()
            return ""
        payload = message.get_payload(decode=True) or b""
        charset = message.get_content_charset() or "utf-8"
        return payload.decode(charset, errors="ignore").strip()

    def _poll_once_blocking(self) -> None:
        if not self._is_configured():
            return

        host = self.settings.email_imap_host or ""
        username = self.settings.email_imap_username or ""
        password = self.settings.email_imap_password or ""
        mailbox = self.settings.email_imap_mailbox
        device_id = self._resolve_device_id()

        with imaplib.IMAP4_SSL(host, self.settings.email_imap_port) as client:
            client.login(username, password)
            client.select(mailbox)
            status, data = client.search(None, "UNSEEN")
            if status != "OK":
                return

            uid_list = (data[0] or b"").split()
            for uid_bytes in uid_list:
                uid = uid_bytes.decode("utf-8", errors="ignore")
                if not uid or uid in self._seen_uids:
                    continue

                status, message_data = client.fetch(uid_bytes, "(RFC822)")
                if status != "OK" or not message_data:
                    continue

                raw = message_data[0][1]
                if not raw:
                    continue

                msg = message_from_bytes(raw, policy=policy.default)
                sender = (msg.get("From") or username).strip()
                subject = (msg.get("Subject") or "").strip()
                body = self._extract_plain_text(msg)
                if not body:
                    body = subject

                message_date = msg.get("Date")
                if message_date:
                    try:
                        timestamp = parsedate_to_datetime(message_date)
                        if timestamp.tzinfo is None:
                            timestamp = timestamp.replace(tzinfo=timezone.utc)
                    except Exception:
                        timestamp = datetime.now(tz=timezone.utc)
                else:
                    timestamp = datetime.now(tz=timezone.utc)

                result = self.store.ingest(
                    InboundPayload(
                        sender=sender,
                        timestamp=timestamp,
                        message_body=body,
                        source=InboundSource.email_imap,
                        device_id=device_id,
                    ),
                    subject=subject,
                )
                logger.info("imap message uid=%s status=%s reason=%s", uid, result.status, result.reason)
                self._seen_uids.add(uid)

    async def poll_once(self) -> None:
        if not self._is_configured():
            await asyncio.sleep(0)
            return
        await asyncio.to_thread(self._poll_once_blocking)

    async def run_forever(self) -> None:
        if not self._is_configured():
            logger.info("email monitor disabled (imap credentials not configured)")
            return
        self.running = True
        logger.info(
            "email monitor started host=%s mailbox=%s user=%s",
            self.settings.email_imap_host,
            self.settings.email_imap_mailbox,
            self.settings.email_imap_username,
        )
        while self.running:
            try:
                await self.poll_once()
            except Exception as exc:  # pragma: no cover - keep worker alive
                logger.exception("email monitor poll failed: %s", exc)
            await asyncio.sleep(self.poll_seconds)

    def stop(self) -> None:
        self.running = False

    def ingest_simulated_email(self, sender: str, subject: str, body: str, device_id: str) -> None:
        payload = InboundPayload(
            sender=sender,
            timestamp=datetime.now(tz=timezone.utc),
            message_body=body,
            source=InboundSource.email_imap,
            device_id=device_id,
        )
        self.store.ingest(payload, subject=subject)
