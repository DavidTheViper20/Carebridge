# CareBridge Shortcut Recipe (working setup)

This builds one reusable shortcut named `CareBridge Message Relay` and one test shortcut named `CareBridge Test Callback`.

## 1) Create shortcut: CareBridge Message Relay

Actions in this order:

1. `Get Contents of Shortcut Input`
2. `If` input `contains` `Appointment`
3. `Otherwise If` input `contains` `Northern Health`
4. `Otherwise If` input `contains` `Health Practitioner`
5. `If` block body:
- `Text` action with JSON:
```json
{
  "sender": "[Sender from trigger]",
  "timestamp": "[Current Date in ISO8601]",
  "message_body": "[Shortcut Input]",
  "source": "imessage_shortcut",
  "device_id": "[Device ID from app onboarding]"
}
```
- `Get Contents of URL`
- URL: `http://YOUR_BACKEND_HOST:8000/webhook/imessage`
- Method: `POST`
- Request body: `JSON` (map fields above)
- Header (production): `x-carebridge-signature` = `sha256=<HMAC_HEX>`
- Local dev shortcut mode: if backend `.env` has `ALLOW_UNSIGNED_WEBHOOKS_DEV=true`, you can omit the signature header.

## 2) Create shortcut: CareBridge Test Callback

Actions:

1. `Text` action:
```json
{
  "sender": "CareBridge Test",
  "timestamp": "[Current Date in ISO8601]",
  "message_body": "Shortcut test callback",
  "source": "test_callback",
  "device_id": "[Device ID from app onboarding]"
}
```
2. `Get Contents of URL`
- URL: `http://YOUR_BACKEND_HOST:8000/webhook/test-callback`
- Method: `POST`
- Request body: JSON
- Header (production): `x-carebridge-signature` = `sha256=<HMAC_HEX>`
- Local dev shortcut mode: signature header optional when `ALLOW_UNSIGNED_WEBHOOKS_DEV=true`.

## 3) Automation hookup

1. Shortcuts -> Automation -> `+` -> `Message`
2. Condition contains any keyword:
- Appointment
- Northern Health
- Health Practitioner
3. Action: `Run Shortcut` -> `CareBridge Message Relay`
4. First trigger: user taps `Allow`

## 4) Optional fallback automations

1. Daily run automation
2. Run when CareBridge app opens

## Notes

- iOS app cannot read full iMessage inbox directly. This shortcut-based relay is required.
- You must provide a real iCloud share link for user one-tap install.
- In app code, set `shortcutShareURLString` in `AppViewModel.swift` to your shared iCloud link.
