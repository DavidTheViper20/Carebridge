from __future__ import annotations

from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "CareBridge Assistant Backend"
    env: str = "development"
    webhook_hmac_secret: str = "CHANGE_ME_IN_ENV"
    dedupe_window_seconds: int = 3600
    minimal_retention_mode: bool = True
    max_retained_messages: int = 250
    email_poll_seconds: int = 300
    email_poll_enabled: bool = False
    email_imap_host: str | None = None
    email_imap_port: int = 993
    email_imap_username: str | None = None
    email_imap_password: str | None = None
    email_imap_mailbox: str = "INBOX"
    email_imap_device_id: str | None = None
    pii_redacted_logs: bool = True
    allow_unsigned_webhooks_dev: bool = False
    public_base_url: str = "http://127.0.0.1:8000"

    gmail_client_id: str | None = None
    gmail_client_secret: str | None = None
    gmail_redirect_uri: str = "http://127.0.0.1:8000/email/oauth/callback"

    outlook_client_id: str | None = None
    outlook_client_secret: str | None = None
    outlook_redirect_uri: str = "http://127.0.0.1:8000/email/oauth/callback"

    openai_api_key: str | None = None
    openai_model: str = "gpt-4o-mini"
    assistant_system_prompt: str = (
        "You are CareBridge, a calm cancer care assistant for this user only. "
        "Help with documents, appointments, reminders, and planning. "
        "Never provide diagnosis. Be concise, practical, and safety-aware."
    )

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()
