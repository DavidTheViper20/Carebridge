from __future__ import annotations

from datetime import datetime, timezone
from threading import Lock
from uuid import uuid4
from typing import Dict, List, Optional

from app.config import Settings
from app.dedupe import DedupeWindow
from app.models import (
    AutomationHealthStatus,
    EmailConnectionStatus,
    EmailProvider,
    InboundMessage,
    InboundPayload,
    InboundSource,
    IngestResponse,
    ExtractedTask,
)
from app.parser import (
    classify_intent,
    contains_carebridge_keywords,
    extract_appointment_details,
    hash_message,
    suggest_calendar_entry,
)


class InMemoryStore:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.lock = Lock()
        self.messages: List[InboundMessage] = []
        self.tasks: List[ExtractedTask] = []
        self.callbacks: Dict[str, datetime] = {}
        self.email_connections: Dict[str, EmailConnectionStatus] = {}
        self.dedupe = DedupeWindow(settings.dedupe_window_seconds)

    def _trim_if_needed(self) -> None:
        if not self.settings.minimal_retention_mode:
            return
        self.messages = self.messages[-self.settings.max_retained_messages :]
        self.tasks = self.tasks[-self.settings.max_retained_messages :]

    def mark_callback(self, device_id: str, ts: Optional[datetime] = None) -> None:
        self.callbacks[device_id] = ts or datetime.now(tz=timezone.utc)

    def health(self, device_id: str) -> AutomationHealthStatus:
        with self.lock:
            callback = self.callbacks.get(device_id)
            email_status = self.email_connections.get(device_id)
            return AutomationHealthStatus(
                device_id=device_id,
                shortcuts_connected=callback is not None,
                email_monitoring_enabled=bool(email_status and email_status.connected),
                last_test_callback_at=callback,
            )

    def mark_email_pending(self, device_id: str, email: str, provider: EmailProvider) -> EmailConnectionStatus:
        status = EmailConnectionStatus(
            device_id=device_id,
            provider=provider,
            email=email,
            connected=False,
            pending_authorization=True,
            connected_at=None,
            last_error=None,
        )
        with self.lock:
            self.email_connections[device_id] = status
        return status

    def mark_email_connected(self, device_id: str, email: str, provider: EmailProvider) -> EmailConnectionStatus:
        status = EmailConnectionStatus(
            device_id=device_id,
            provider=provider,
            email=email,
            connected=True,
            pending_authorization=False,
            connected_at=datetime.now(tz=timezone.utc),
            last_error=None,
        )
        with self.lock:
            self.email_connections[device_id] = status
        return status

    def mark_email_error(self, device_id: str, email: Optional[str], provider: Optional[EmailProvider], error: str) -> EmailConnectionStatus:
        status = EmailConnectionStatus(
            device_id=device_id,
            provider=provider,
            email=email,
            connected=False,
            pending_authorization=False,
            connected_at=None,
            last_error=error,
        )
        with self.lock:
            self.email_connections[device_id] = status
        return status

    def email_status(self, device_id: str) -> EmailConnectionStatus:
        with self.lock:
            return self.email_connections.get(device_id) or EmailConnectionStatus(device_id=device_id)

    def ingest(self, payload: InboundPayload, subject: Optional[str] = None) -> IngestResponse:
        with self.lock:
            if payload.source == InboundSource.test_callback:
                self.mark_callback(payload.device_id, payload.timestamp)
                return IngestResponse(status="processed", reason="test callback registered")

            # Any iMessage shortcut hit proves connectivity for this device.
            if payload.source == InboundSource.imessage_shortcut:
                self.mark_callback(payload.device_id, payload.timestamp)

            if not payload.message_body.strip():
                return IngestResponse(status="ignored", reason="empty message body")

            content = payload.message_body if subject is None else f"{subject}\n{payload.message_body}"
            if not contains_carebridge_keywords(content):
                return IngestResponse(status="ignored", reason="no tracked keyword")

            content_hash = hash_message(payload.sender, payload.timestamp, content, payload.source.value)
            if self.dedupe.is_duplicate(content_hash, payload.timestamp):
                return IngestResponse(status="duplicate", reason="dedupe window")

            message_id = str(uuid4())
            intent = classify_intent(content)
            message = InboundMessage(
                id=message_id,
                sender=payload.sender,
                timestamp=payload.timestamp,
                received_at=datetime.now(tz=timezone.utc),
                source=payload.source,
                device_id=payload.device_id,
                subject=subject,
                body=payload.message_body,
                hash=content_hash,
                intent=intent,
            )
            self.messages.append(message)

            extracted = extract_appointment_details(payload.message_body, payload.timestamp)
            calendar = suggest_calendar_entry(payload.sender, extracted, payload.message_body)
            task = ExtractedTask(
                id=str(uuid4()),
                message_id=message_id,
                summary=f"{intent.replace('_', ' ').title()} detected",
                details=extracted,
                confidence=float(extracted.get("confidence") or 0.4),
                calendar_suggestion=calendar,
            )
            self.tasks.append(task)
            self._trim_if_needed()
            return IngestResponse(status="processed", message_id=message_id)

    def get_feed(self, device_id: Optional[str] = None) -> Dict[str, List[dict]]:
        with self.lock:
            messages = self.messages
            tasks = self.tasks
            if device_id:
                messages = [m for m in messages if m.device_id == device_id]
                task_ids = {m.id for m in messages}
                tasks = [t for t in tasks if t.message_id in task_ids]
            return {
                "messages": [m.model_dump(mode="json") for m in reversed(messages)],
                "tasks": [t.model_dump(mode="json") for t in reversed(tasks)],
            }
