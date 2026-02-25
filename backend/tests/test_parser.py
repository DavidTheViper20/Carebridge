from datetime import datetime, timezone

from app.parser import contains_carebridge_keywords, extract_appointment_details


def test_keyword_matching_detects_required_terms() -> None:
    text = "Your Appointment with Northern Health is now booked"
    assert contains_carebridge_keywords(text)


def test_extract_appointment_details_returns_confidence_and_datetime() -> None:
    fallback = datetime(2026, 2, 25, 10, 0, tzinfo=timezone.utc)
    body = "Appointment with Dr Smith on March 12 2026 at 2:30 PM at Cancer Clinic"
    details = extract_appointment_details(body, fallback)

    assert details["start_iso"] is not None
    assert float(details["confidence"]) > 0.5
    assert details["location"] is not None
