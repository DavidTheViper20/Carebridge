#!/usr/bin/env python3
"""Generate `x-carebridge-signature` for a JSON payload file."""

from __future__ import annotations

import argparse
import hmac
import json
from hashlib import sha256
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--secret", required=True, help="Webhook HMAC secret")
    parser.add_argument("--payload", required=True, help="Path to JSON payload")
    args = parser.parse_args()

    payload_path = Path(args.payload)
    payload_data = json.loads(payload_path.read_text(encoding="utf-8"))
    raw = json.dumps(payload_data, separators=(",", ":"), ensure_ascii=True).encode("utf-8")
    digest = hmac.new(args.secret.encode("utf-8"), raw, sha256).hexdigest()
    print(f"sha256={digest}")


if __name__ == "__main__":
    main()
