# Server push messages (FCM)

The backend tells the kiosk about server-side changes with Firebase Cloud
Messaging **data messages** — the same ones the field app gets (`type` =
the backend's `core.push.MessageType`, every value a string). The kiosk
registers its FCM token as `client_type: kiosk` at
`POST /v1/devices/register-fcm/`, for the signed-in kiosk user, so it gets the
events for the kiosk's group.

| Event | What the kiosk does |
|---|---|
| `catalog_updated` | Checks the catalog version and downloads the new one when the kiosk is idle |
| FCM "messages dropped" | Same re-check (events were missed while offline) |
| anything else | Ignored (logged) |

The catalog is also checked on startup and whenever the app resumes, so a
kiosk without push still catches up.

## Idle only

A catalog import empties the catalog before refilling it, so it never runs
while a shopper is in a session. An update found mid-session waits until the
kiosk is back on the home screen (`kioskIdleProvider`). A shopper who taps
Start during an import sees "Updating products" until it finishes.

## Adding an event

1. `lib/src/features/push/domain/server_event.dart` — add a `final class`
   extending `ServerEvent` with typed getters for its payload, and map its wire
   `type` in `ServerEvent.fromData`.
2. `lib/src/features/push/data/server_event_dispatcher.dart` — handle it in
   the `switch`. The switch is exhaustive over the sealed class, so the build
   fails until the new event is handled.
3. Backend: make sure the event's recipients include the kiosk user (see
   `core/events.py`). Events carrying `tenant_id` / `group_id` are dropped by a
   kiosk of another tenant / group before they reach the switch.

## Firebase setup (once per environment)

The kiosk's Android app (`com.ivis.kiosk`) must be registered in the
environment's Firebase project:

| `ENV` | Firebase project |
|---|---|
| `local` | `inventory-visibility-2026-dev` |
| `prod` | `inventory-visibility-2026` |

Firebase console → Project settings → Add app → Android, package
`com.ivis.kiosk`. The kiosk shares the project with the field app
(`com.ivis.app`), so three of the four values are the project's own and the
same as in the field app's `google-services.json`; only the App ID is the
kiosk's. Set them in `.env.local` / `.env.prod` (see `.env.example`):

```
FIREBASE_API_KEY=              # project-wide: client[].api_key[0].current_key
FIREBASE_APP_ID=               # the KIOSK app's client_info.mobilesdk_app_id
FIREBASE_MESSAGING_SENDER_ID=  # project-wide: project_info.project_number
FIREBASE_PROJECT_ID=           # project-wide: project_info.project_id
```

Don't reuse the field app's App ID: it is bound to `com.ivis.app`, so the
kiosk's tokens would be attributed to the field app and break if the API key
is ever restricted to registered apps.

Without them push is off (the log says `Push: no Firebase settings`) and the
kiosk relies on its startup / resume checks. The device needs Google Play
services for FCM.
