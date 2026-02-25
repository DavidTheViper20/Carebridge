# CareBridge Assistant MVP

CareBridge Assistant is an iOS + FastAPI MVP for cancer patients and caregivers that ingests care-related incoming messages/email, classifies intent, extracts scheduling details, and suggests user-confirmed calendar actions.

## Platform constraints respected

- iOS app does **not** read the full iMessage inbox directly.
- iMessage ingestion uses user-owned iOS Shortcuts automations that forward matching messages to backend webhook.
- Email ingestion runs on backend (IMAP/provider webhook scaffold).

## Repo layout

- `ios/CareBridgeAssistant`: SwiftUI iOS app project (`.xcodeproj`) targeting iOS 18+
- `backend`: FastAPI ingestion backend and tests
- `shortcuts`: Sample payload JSON and shortcut setup template
- `.env.example`: environment configuration template

## iOS app highlights

- SwiftUI + MVVM architecture
- Onboarding flow with required screens:
  1. Welcome
  2. Account + email connection
  3. Patient + practitioner details
  4. iMessage syncing
  5. Connectivity check (test callback verification)
  6. Setup complete (consent)
  7. Home dashboard
- Dashboard includes:
  - Assistant card with voice interaction ring
  - Quick Actions: File Management + Appointments
  - Settings page for connection/dev controls
- Calendar workflow:
  - `Confirm`, `Edit`, `Dismiss`
  - EventKit write occurs only after explicit user confirm
- Accessibility:
  - VoiceOver labels on key controls
  - Dynamic Type friendly typography
- Demo mode is off by default

## Backend highlights

- FastAPI endpoints:
  - `GET /health`
  - `POST /webhook/imessage` (HMAC signed)
  - `POST /webhook/test-callback` (HMAC signed)
  - `POST /email/ingest` (HMAC signed)
  - `POST /email/simulate` (demo helper)
  - `GET /email/oauth/start` (Gmail/Outlook auth URL)
  - `GET /email/oauth/callback` (provider callback)
  - `GET /email/oauth/dev-complete` (local dev callback helper)
  - `GET /email/status/{device_id}` (approval status for app)
  - `GET /onboarding/connectivity/{device_id}`
  - `GET /feed`
  - `GET /debug/state`
- Optional background email monitor:
  - IMAP polling worker ingests unread mail into app feed when enabled via `.env`
- Keyword parsing:
  - `Appointment`
  - `Northern Health`
  - `Health Practitioner`
- Dedupe: SHA256 message hash + time window
- Security/privacy:
  - Signed webhook payload verification
  - Minimal retention mode
  - PII-redacted logging
  - No credential hardcoding

## Assistant architecture

Provider-agnostic protocol with tool-style functions:

- `extract_appointment_details`
- `suggest_calendar_entry`
- `create_calendar_event` (user-confirmed only)

TTS:

- `TTSService` protocol and ElevenLabs-ready stub (`TODO` for credentialed API integration)

## Run backend

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp ../.env.example .env
uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

One-click launcher (macOS Finder/desktop):

- Double-click [start_backend.command](</Users/davidnaguib/Documents/New project/CareBridgeAssistant/start_backend.command>)
- It opens in Terminal, prepares `.venv`, installs deps if missing, and starts backend on `0.0.0.0:8000`

## Run backend tests

```bash
cd backend
source .venv/bin/activate
pytest -q
```

Tests included:

- Unit: parser keyword/extraction
- Unit: dedupe window behavior
- Integration: webhook test callback + ingest + feed read

## Run iOS app

1. Open `ios/CareBridgeAssistant/CareBridgeAssistant.xcodeproj` in Xcode 16+.
2. Select iPhone 17 simulator.
3. Build and run.
4. For simulator mode, keep backend running on `http://127.0.0.1:8000`.

For physical iPhone testing on same Wi-Fi:

1. In [BackendClient.swift](</Users/davidnaguib/Documents/New project/CareBridgeAssistant/ios/CareBridgeAssistant/CareBridgeAssistant/Services/BackendClient.swift>), uncomment the `192.168.1.139` base URL line.
2. Keep backend running with host `0.0.0.0`.

Shortcut setup assets:

- [CareBridge_Shortcut_Recipe.md](</Users/davidnaguib/Documents/New project/CareBridgeAssistant/shortcuts/CareBridge_Shortcut_Recipe.md>)
- [CareBridge_Shortcut_Config.template.json](</Users/davidnaguib/Documents/New project/CareBridgeAssistant/shortcuts/CareBridge_Shortcut_Config.template.json>)

In-app install link:

- Set your real iCloud shared shortcut URL in [AppViewModel.swift](</Users/davidnaguib/Documents/New project/CareBridgeAssistant/ios/CareBridgeAssistant/CareBridgeAssistant/ViewModels/AppViewModel.swift>) at `shortcutShareURLString`.

## Signed webhook notes

Backend expects `x-carebridge-signature` header in the format:

`sha256=<hmac_sha256_hex(raw_request_body)>`

Use `WEBHOOK_HMAC_SECRET` from `.env` as HMAC key.

Helper script:

```bash
python3 docs/sign_payload.py --secret "$WEBHOOK_HMAC_SECRET" --payload shortcuts/sample_imessage_payload.json
```

Local dev shortcut mode:

- Set `ALLOW_UNSIGNED_WEBHOOKS_DEV=true` in `.env` to accept webhook calls without `x-carebridge-signature` during setup/testing.
- Keep `ALLOW_UNSIGNED_WEBHOOKS_DEV=false` for production.

Email OAuth setup:

- App calls `GET /email/oauth/start` with provider/email/device id.
- Backend returns provider auth URL.
- After browser approval, callback marks connection and app verifies with `GET /email/status/{device_id}`.
- For local testing without provider credentials, backend falls back to `/email/oauth/dev-complete`.
- For production, set `GMAIL_CLIENT_ID`/`OUTLOOK_CLIENT_ID` and related redirect/secret vars in `.env`.

Email IMAP polling setup (real inbound email ingestion):

- In `backend/.env`, set:
  - `EMAIL_POLL_ENABLED=true`
  - `EMAIL_IMAP_HOST=imap-mail.outlook.com` (Outlook/Hotmail) or `imap.gmail.com` (Gmail)
  - `EMAIL_IMAP_PORT=993`
  - `EMAIL_IMAP_USERNAME=<your full email>`
  - `EMAIL_IMAP_PASSWORD=<app password or mailbox password>`
  - `EMAIL_IMAP_DEVICE_ID=<device id shown in app>`
- Restart backend.
- Send an email containing one tracked keyword: `appointment`, `northern health`, or `health practitioner`.
- Open app and refresh feed.

## Important iOS limitations

- Apple does not allow third-party apps to read full iMessage inbox content.
- This MVP intentionally uses Shortcuts-triggered forwarding under user control.
- Any future messaging integrations should remain within Apple platform policy.

## TODO markers for credentialed integrations

- `backend/app/main.py` (`/email/oauth/callback`): provider token exchange + encrypted token storage
- `ios/.../TTSPlayback.swift`: ElevenLabs API call and secure key handling
- `shortcuts/shortcut_template_steps.md`: package HMAC signing helper in shortcut
