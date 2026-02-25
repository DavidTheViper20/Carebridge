import hmac
import json
import os
from datetime import datetime, timezone
from hashlib import sha256

from fastapi.testclient import TestClient

os.environ["WEBHOOK_HMAC_SECRET"] = "integration-test-secret"

from app.main import create_app
from app.config import Settings


def sign(payload: dict, secret: str) -> tuple[str, bytes]:
    raw = json.dumps(payload, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    digest = hmac.new(secret.encode("utf-8"), raw, sha256).hexdigest()
    return f"sha256={digest}", raw


def test_test_callback_and_feed_ingest() -> None:
    settings = Settings(webhook_hmac_secret="integration-test-secret")
    app = create_app(settings=settings)
    client = TestClient(app)

    callback_payload = {
        "sender": "Shortcut Test",
        "timestamp": datetime.now(tz=timezone.utc).isoformat(),
        "message_body": "Connectivity verification",
        "source": "test_callback",
        "device_id": "sim-001",
    }

    callback_signature, _ = sign(callback_payload, settings.webhook_hmac_secret)
    callback_res = client.post(
        "/webhook/test-callback",
        json=callback_payload,
        headers={"x-carebridge-signature": callback_signature},
    )
    assert callback_res.status_code == 200
    assert callback_res.json()["status"] == "processed"

    keyword_payload = {
        "sender": "Northern Health",
        "timestamp": datetime.now(tz=timezone.utc).isoformat(),
        "message_body": "Appointment reminder: March 15 2026 at 9:00 AM",
        "source": "imessage_shortcut",
        "device_id": "sim-001",
    }

    keyword_signature, _ = sign(keyword_payload, settings.webhook_hmac_secret)
    webhook_res = client.post(
        "/webhook/imessage",
        json=keyword_payload,
        headers={"x-carebridge-signature": keyword_signature},
    )
    assert webhook_res.status_code == 200
    assert webhook_res.json()["status"] == "processed"

    status_res = client.get("/onboarding/connectivity/sim-001")
    assert status_res.status_code == 200
    assert status_res.json()["shortcuts_connected"] is True

    feed_res = client.get("/feed", params={"device_id": "sim-001"})
    assert feed_res.status_code == 200
    assert len(feed_res.json()["messages"]) == 1
    assert len(feed_res.json()["tasks"]) == 1


def test_imessage_webhook_accepts_body_alias_payload() -> None:
    settings = Settings(webhook_hmac_secret="integration-test-secret")
    app = create_app(settings=settings)
    client = TestClient(app)

    keyword_payload = {
        "sender": "Care Team",
        "timestamp": datetime.now(tz=timezone.utc).isoformat(),
        "body": {"text": "Northern Health appointment reminder"},
        "source": "imessage_shortcut",
        "device_id": "sim-002",
    }

    signature, _ = sign(keyword_payload, settings.webhook_hmac_secret)
    webhook_res = client.post(
        "/webhook/imessage",
        json=keyword_payload,
        headers={"x-carebridge-signature": signature},
    )
    assert webhook_res.status_code == 200
    assert webhook_res.json()["status"] == "processed"
