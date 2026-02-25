# CareBridge iMessage Shortcut Template (MVP)

Use an iOS Shortcut Automation with these actions:

1. Trigger: Message received from selected contacts or unknown senders.
2. Add `If` condition with message body contains any keyword:
   - Appointment
   - Northern Health
   - Health Practitioner
3. Build JSON dictionary fields:
   - sender
   - timestamp (ISO8601)
   - message_body
   - source = imessage_shortcut
   - device_id
4. Compute `x-carebridge-signature` as `sha256=<hex_hmac(payload)>` using your shared secret.
5. Call `POST /webhook/imessage` with JSON payload and signature header.
6. Add a dedicated test action that sends `source=test_callback` to `POST /webhook/test-callback`.

Recommended automations:
- Daily safety run (once per day).
- Run when CareBridge app opens (fallback catch-up run).

TODO: Replace manual HMAC signing step with a packaged shortcut action module.
