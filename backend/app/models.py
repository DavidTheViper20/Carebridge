from __future__ import annotations

from datetime import datetime
from enum import Enum
from typing import Literal

from pydantic import BaseModel, Field


class InboundSource(str, Enum):
    imessage_shortcut = "imessage_shortcut"
    email_webhook = "email_webhook"
    email_imap = "email_imap"
    test_callback = "test_callback"


class EmailProvider(str, Enum):
    gmail = "gmail"
    outlook = "outlook"


class UserProfile(BaseModel):
    name: str
    email: str


class PractitionerProfile(BaseModel):
    name: str
    clinic: str | None = None
    email: str | None = None
    phone: str | None = None


class InboundPayload(BaseModel):
    sender: str
    timestamp: datetime
    message_body: str = Field(default="", min_length=0)
    source: InboundSource
    device_id: str


class EmailIngressPayload(BaseModel):
    sender: str
    timestamp: datetime
    subject: str
    body: str
    device_id: str
    source: Literal[InboundSource.email_webhook, InboundSource.email_imap] = InboundSource.email_webhook


class InboundMessage(BaseModel):
    id: str
    sender: str
    timestamp: datetime
    received_at: datetime
    source: InboundSource
    device_id: str
    subject: str | None = None
    body: str
    hash: str
    intent: str


class CalendarSuggestion(BaseModel):
    title: str
    start_iso: str | None = None
    end_iso: str | None = None
    location: str | None = None
    notes: str
    confidence: float


class ExtractedTask(BaseModel):
    id: str
    message_id: str
    summary: str
    details: dict[str, str | float | None]
    confidence: float
    status: Literal["new", "confirmed", "dismissed"] = "new"
    calendar_suggestion: CalendarSuggestion


class AutomationHealthStatus(BaseModel):
    device_id: str
    shortcuts_connected: bool
    email_monitoring_enabled: bool
    last_test_callback_at: datetime | None = None


class IngestResponse(BaseModel):
    status: Literal["processed", "ignored", "duplicate"]
    message_id: str | None = None
    reason: str | None = None


class EmailOAuthStartResponse(BaseModel):
    provider: EmailProvider
    auth_url: str
    state: str
    dev_mode: bool


class EmailConnectionStatus(BaseModel):
    device_id: str
    provider: EmailProvider | None = None
    email: str | None = None
    connected: bool = False
    pending_authorization: bool = False
    connected_at: datetime | None = None
    last_error: str | None = None


class AssistantChatRequest(BaseModel):
    device_id: str
    message: str
    context: list[str] = []


class AssistantChatResponse(BaseModel):
    reply: str
    model: str
