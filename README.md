# $ØMB Remote

An iPhone remote for your $ØMB **Home** hub (the Vault backend running on your PC) and your cloud **Vault**,
reached over your Tailscale network. Laid out like a PDA / universal remote: a status LCD on top, the screen in
the middle, and hardware-style keys under your thumb.

| Key | Screen |
| --- | --- |
| **Home** → Devices | Lights on/off, TVs (power, opens the remote), other things on the network |
| **Home** → Remote | D-pad, OK, back, home, play, volume, mute for Roku and Sony BRAVIA |
| **Home** → List | The shared shopping list |
| **Home** → Agenda | Upcoming events from the Home dashboard |
| **Vault** → Status | Unread, sessions, modules, accounts, plus Home ⇄ Vault sync with "Sync now" |
| **Vault** → Inbox | Vault notifications; tapping one marks it read |
| **Vault** → Activity | Recent Vault activity, warnings first in the headline |

## Install

1. Push to `main`. GitHub Actions scans for secrets, builds an unsigned `OMBRemote.ipa`, and attaches it to the
   **latest** release.
2. Install it with Sling, the same way as PhotoSift.
3. Turn on Tailscale on the iPhone, open $ØMB, and sign in to each server:
   - Home: `http://<your-pc>.<tailnet>.ts.net:5000` (the hub from `.homehub/start-homehub.ps1`)
   - Vault: `https://<vault>.<tailnet>.ts.net`

   "Also sign in to Vault" reuses the same login for the other server, if it's set up.

## How it connects

- The app does **not** contain or ask for any Tailscale key. It rides on the Tailscale app's VPN and only checks
  that the iPhone has a `100.64.0.0/10` tailnet address, so the LCD can say "TAILNET OFF" instead of a vague error.
- It talks to the existing JWT API: `/api/v1/auth/*`, `/api/v1/smarthome/*`, `/api/v1/dashboard/overview`,
  `/api/v1/notifications`, `/api/v1/sync/*`. Every one of those routes already requires a login. The app
  doesn't use the TV launcher's shared `X-TV-Key` routes.
- Plain `http` is accepted only for `*.ts.net` names and `100.64.0.0/10` addresses (WireGuard already encrypts
  that traffic). Anything else must be `https`; the app refuses to send a password over plain http to the internet.

## Security and privacy

- **No secrets in the repo.** Server addresses are typed in on the phone. CI runs gitleaks over the full git
  history before every build, and `.gitignore` blocks env files, keys and local xcconfigs.
- **Tokens:** the refresh token sits in the Keychain (`AfterFirstUnlockThisDeviceOnly`, not synced, not in
  backups). The access token is memory-only. Passwords are never stored; iOS Passwords can autofill the form.
- **Sign out** revokes the session on the server, not just on the phone.
- **Errors** shown to you are plain sentences. Server error text, URLs and stack traces are never displayed.
- **Cached data** (device names, list, agenda, notifications) is written with complete file protection,
  excluded from iCloud backup, and can be wiped in Settings.
- **App switcher / Control Center** snapshots show a cover, not your data.
- **Face ID lock** with passcode fallback, after a grace period you choose.
- No analytics, no third-party SDKs, no web fonts. A privacy manifest is included.

## Interruptions this handles

| What happens | What the app does |
| --- | --- |
| Call, banner, Control Center mid-action | Taps only fire on release. In-flight commands get background time to finish. |
| Switch apps mid-request / screen locks | Requests run inside a background task so the result (and any new token) is saved. |
| Token rotation interrupted | Refreshes are single-flight and the new refresh token is saved before anything else. |
| iOS kills the app | Selected server, screen, TV and your half-typed list item are restored. |
| Back 3 days later | Last data shows instantly with its age in the LCD; tokens refresh quietly; if the session expired you land on sign-in with your username kept. |
| Face ID fails | Falls back to the passcode; the lock screen says what happened and offers another try. |
| Low Power Mode | Polling drops from every 15 s to every 60 s; the LCD shows LOW POWER. |
| Network flips (Wi-Fi ⇄ cellular, Tailscale off) | Detected live; the LCD and the key LEDs show it. |
| A retried power command | Power is always sent as explicit on/off, never toggle, so a retry can't flip it back. |

## Design system

All tokens live in `App/Core/Theme.swift`: one palette (the Vault's oxblood theme, one accent), a spacing scale,
nested radii computed as inner = outer − padding, a type scale with tabular numbers for anything that changes, and
one `Icon` table so every symbol has the same weight. Monospace is only used on the LCD. Loading states are
skeleton rows plus the LCD sweep; actions confirm with a green flash and haptic, or a red shake.

## Build locally (on a Mac)

```sh
brew install xcodegen
xcodegen generate
open OMBRemote.xcodeproj
```
