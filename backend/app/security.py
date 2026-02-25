from __future__ import annotations

import hmac
import re
from hashlib import sha256


PHONE_PATTERN = re.compile(r"\b(?:\+?1[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}\b")
EMAIL_PATTERN = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")


from typing import Optional


def verify_hmac_signature(payload: bytes, signature_header: Optional[str], secret: str) -> bool:
    if not signature_header:
        return False

    expected = hmac.new(secret.encode("utf-8"), payload, sha256).hexdigest()
    provided = signature_header.strip().replace("sha256=", "")
    return hmac.compare_digest(expected, provided)


def redact_pii(text: str) -> str:
    redacted = EMAIL_PATTERN.sub("[email-redacted]", text)
    return PHONE_PATTERN.sub("[phone-redacted]", redacted)
