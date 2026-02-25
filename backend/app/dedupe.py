from __future__ import annotations

from datetime import datetime, timedelta


class DedupeWindow:
    def __init__(self, window_seconds: int) -> None:
        self.window = timedelta(seconds=window_seconds)
        self.seen: dict[str, datetime] = {}

    def is_duplicate(self, message_hash: str, timestamp: datetime) -> bool:
        known = self.seen.get(message_hash)
        if not known:
            self.seen[message_hash] = timestamp
            return False
        if abs(timestamp - known) <= self.window:
            return True
        self.seen[message_hash] = timestamp
        return False
