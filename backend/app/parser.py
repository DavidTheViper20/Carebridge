from __future__ import annotations

import hashlib
import re
from datetime import datetime
from typing import Dict, Optional, Tuple, Union

from dateutil import parser as date_parser

from app.models import CalendarSuggestion

KEYWORDS = ("appointment", "northern health", "health practitioner")


def normalize_text(text: str) -> str:
    return re.sub(r"\s+", " ", text.strip()).lower()


def contains_carebridge_keywords(text: str) -> bool:
    normalized = normalize_text(text)
    return any(keyword in normalized for keyword in KEYWORDS)


def classify_intent(text: str) -> str:
    normalized = normalize_text(text)
    if "appointment" in normalized:
        return "appointment"
    if "northern health" in normalized:
        return "system_notice"
    if "health practitioner" in normalized:
        return "practitioner_follow_up"
    return "general"


def hash_message(sender: str, timestamp: datetime, body: str, source: str) -> str:
    basis = "|".join(
        [
            normalize_text(sender),
            timestamp.replace(second=0, microsecond=0).isoformat(),
            normalize_text(body),
            source,
        ]
    )
    return hashlib.sha256(basis.encode("utf-8")).hexdigest()


def _extract_datetime(text: str, fallback: datetime) -> Tuple[Optional[str], float]:
    try:
        parsed = date_parser.parse(text, fuzzy=True, default=fallback)
        return parsed.isoformat(), 0.76
    except (ValueError, OverflowError):
        return None, 0.42


def extract_appointment_details(body: str, fallback_timestamp: datetime) -> Dict[str, Optional[Union[str, float]]]:
    start_iso, confidence = _extract_datetime(body, fallback_timestamp)
    location_match = re.search(r"(?:at|location)\s+([A-Za-z0-9 ,\-]+)", body, flags=re.IGNORECASE)
    practitioner_match = re.search(r"(?:Dr\.?|Practitioner)\s+([A-Za-z .'-]+)", body, flags=re.IGNORECASE)

    location = location_match.group(1).strip() if location_match else None
    practitioner = practitioner_match.group(1).strip() if practitioner_match else None

    return {
        "start_iso": start_iso,
        "location": location,
        "practitioner": practitioner,
        "confidence": confidence,
    }


def suggest_calendar_entry(sender: str, details: Dict[str, Optional[Union[str, float]]], message_body: str) -> CalendarSuggestion:
    confidence = float(details.get("confidence") or 0.4)
    title = "Cancer Care Appointment"
    if details.get("practitioner"):
        title = f"Appointment with {details['practitioner']}"

    return CalendarSuggestion(
        title=title,
        start_iso=details.get("start_iso"),
        end_iso=None,
        location=details.get("location"),
        notes=f"From: {sender}\n\n{message_body}",
        confidence=confidence,
    )
