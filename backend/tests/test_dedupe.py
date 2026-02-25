from datetime import datetime, timedelta, timezone

from app.dedupe import DedupeWindow


def test_dedupe_window_blocks_duplicates_in_window() -> None:
    dedupe = DedupeWindow(window_seconds=3600)
    ts = datetime(2026, 2, 25, 12, 0, tzinfo=timezone.utc)

    assert dedupe.is_duplicate("same-hash", ts) is False
    assert dedupe.is_duplicate("same-hash", ts + timedelta(minutes=15)) is True
    assert dedupe.is_duplicate("same-hash", ts + timedelta(hours=2)) is False
