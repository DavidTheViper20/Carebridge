from __future__ import annotations

from dataclasses import dataclass
from threading import Lock
from urllib.parse import urlencode
from uuid import uuid4
from typing import Dict, Optional, Tuple

from app.config import Settings
from app.models import EmailProvider


@dataclass
class PendingOAuthState:
    state: str
    device_id: str
    email: str
    provider: EmailProvider


class OAuthStateStore:
    def __init__(self) -> None:
        self._lock = Lock()
        self._states: Dict[str, PendingOAuthState] = {}

    def create(self, device_id: str, email: str, provider: EmailProvider) -> PendingOAuthState:
        state = uuid4().hex
        pending = PendingOAuthState(state=state, device_id=device_id, email=email, provider=provider)
        with self._lock:
            self._states[state] = pending
        return pending

    def consume(self, state: str) -> Optional[PendingOAuthState]:
        with self._lock:
            return self._states.pop(state, None)


def build_oauth_url(
    settings: Settings,
    pending: PendingOAuthState,
    public_base_url: Optional[str] = None,
) -> Tuple[str, bool]:
    provider = pending.provider
    if provider == EmailProvider.gmail and settings.gmail_client_id:
        query = urlencode(
            {
                "client_id": settings.gmail_client_id,
                "redirect_uri": settings.gmail_redirect_uri,
                "response_type": "code",
                "scope": "openid email https://www.googleapis.com/auth/gmail.readonly",
                "access_type": "offline",
                "prompt": "consent",
                "state": pending.state,
                "login_hint": pending.email,
            }
        )
        return f"https://accounts.google.com/o/oauth2/v2/auth?{query}", False

    if provider == EmailProvider.outlook and settings.outlook_client_id:
        query = urlencode(
            {
                "client_id": settings.outlook_client_id,
                "redirect_uri": settings.outlook_redirect_uri,
                "response_type": "code",
                "scope": "openid email profile offline_access User.Read Mail.Read",
                "state": pending.state,
                "login_hint": pending.email,
            }
        )
        return f"https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize?{query}", False

    # Dev fallback path for local end-to-end validation without provider credentials.
    base_url = (public_base_url or settings.public_base_url).rstrip("/")
    dev_query = urlencode({"state": pending.state})
    return f"{base_url}/email/oauth/dev-complete?{dev_query}", True
