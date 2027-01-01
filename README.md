# NODA

NODA (formerly $ØMB Remote) is the phone side of Noda, your home assistant, and the way into your $ØMB **Home** hub (the Vault backend running on your PC) and your cloud **Vault**,
reached over your Tailscale network. Laid out for a glance (design inspired by
[dayGLANCE](https://github.com/krelltunez/dayGLANCE), MIT; see the cleanroom spec in
[docs/cleanroom-dayglance-spec.md](docs/cleanroom-dayglance-spec.md)): the wordmark and a one-line connection
status on top, your day in the middle, and a tab bar with a raised + under your thumb. Home and Vault keep their
screens on underlined tabs at the top.

| Tab | Screen |
| --- | --- |
| **Glance** | A month calendar (dots on busy days, tap a day for its agenda), your to-do list with an add box, then status rings (OKs waiting, replies owed, tasks done, devices online, Vault unread), the crew, today's plan as colour-coded blocks with "in 40 min" / "25m left", what's waiting for you, overdue, heads-up, and tomorrow after 7 pm |
| **Day dial** (top right) | The day as a 24-hour dial: blocks as arcs, an orange hand for now, the running block in the centre, four corner counts, booked and free time. Swipe for other days |
| **Planner** | A paper page per day, laid out like a pocket day planner: big date, the week, the hours on graph paper with your events drawn in, the day's to-dos and a memo you write in. Swipe to turn the page; + opens quick capture |
| **Finance** | For now, Erykah, your paper-trading app on the PS4: equity with a chart you can scrub (1D, 1W, 1M, All), today's P&L, cash and buying power, open positions as cards, Erykah's latest note, her agents and recent trades. Read from the Home hub (`GET /api/v1/erykah/status`), refreshed every 30 s while open, behind Face ID, and read only: nothing here trades |
| **Noda** | Talk to Noda, approve what it asks for, and open the pictures and files it makes. "Add … to my calendar", "schedule …", "add … to my to-do list" and "remind me to …" are done on the phone right away (the event goes on your iPhone's default calendar), so they never reach the hub's device commands |
| **Home** → Devices | Thermostats (room temperature, set point − / +, off / heat / cool), lights on/off, TVs (power, opens the remote), other things on the network |
| **Home** → Remote | D-pad, OK, back, home, play, volume, mute for Roku and Sony BRAVIA |
| **Home** → List | The shared shopping list |
| **Home** → Agenda | Upcoming events from the Home dashboard |
| **Home** → Book | Photo-session bookings (formerly simple_scheduler): confirm, complete, move or cancel, book a client, set hours and closed days |
| **Home** → Fitness | Today's meals with portions and times, daily habits to tick off, the workout with a place to log sets, a button that puts the week's food on the shopping list, and a weigh-in. The next meal is also on Glance. Set up and weekly planning are on the hub's Fitness page, or ask Noda |
| **Vault** → Status | Unread, sessions, modules, accounts, plus Home ⇄ Vault sync with "Sync now" |
| **Vault** → Inbox | Vault notifications; tapping one marks it read |
| **Vault** → Activity | Recent Vault activity, warnings first in the headline |

## Install

1. Push to `main`. GitHub Actions scans for secrets, runs the TrustKit tests, builds an unsigned `OMBRemote.ipa`
   (and `OMBRemote-widgets.ipa`, the same app plus widgets), and attaches both to the **latest** release.
2. Install it with Sling, the same way as PhotoSift.
3. Open NODA and tap **Connect to Tailscale**. Sign in with the account your servers use; the iPhone joins your
   tailnet as `omb-remote`. You don't need the Tailscale app. On your PC, open $ØMB Home and choose **Pair $ØMB Remote**, then scan the QR
   code with the iPhone camera. NODA opens, shows both servers, and fills them in when you tap "Use these servers".
4. Sign in to Home. "Also sign in to Vault" reuses the same login for Vault.

### Addresses come from $ØMB Home

$ØMB Home is the source of truth. The app has no server names built in, and nothing about your tailnet is in this
repo or the build.

- **Pairing link.** The QR code is `ombremote://pair?home=…&vault=…&user=…`, with no keys or tokens in it. The app
  only accepts tailnet addresses (`*.ts.net` or `100.64.0.0/10`) and always asks before using them, so a stray QR
  code can't point the remote at someone else's server.
- **Kept in sync.** After you sign in to Home, and once per launch, the app reads `GET /api/v1/remote/config` from
  the hub (login required) and fills in the Vault address. On the hub this comes from `REMOTE_VAULT_URL`, or
  `SYNC_PEER_URL` when that isn't set; Home's own address comes from `REMOTE_HOME_URL`. A Vault you're signed in to
  is never moved silently, because that ends its session. Scan the code again to switch.
- You can still type an address on the sign-in screen.

## Trust layer (PDA phase 1)

Everything the app does goes through one gate (`Packages/TrustKit`, unit-tested in CI):

- **Action modes.** Every action kind is Automatic, Ask first or Remind only. Sending, paying, moving money,
  cancelling, deleting, calls, sharing, booking and rescheduling can never be set below Ask first.
- **Outside content is data.** Anything prompted by an email, text, web page, PDF or server notification can only
  create a proposal. Only the Approve button on the approval sheet mints an approval, bound to that exact request.
- **Activity log.** What, why, the data used, the mode, where it came from, your decision, the result and an undo
  where possible. Settings → Activity log (Face ID), backed up to the Home hub (`/api/v1/pda`).
- **Calm notifications.** Safety and time-critical items interrupt; everything else waits for the morning brief,
  optional midday check or evening wrap-up. The wrap-up lists automations that failed or went stale.
- **Focus shield and off-hours guard.** A focus block or an iOS Focus with the NODA filter holds non-urgent items;
  work items wait for the morning outside work hours.
- **Export.** Settings → Export your data: everything as JSON, CSVs, and the agenda as ICS.

## Daily loop (PDA phase 2)

- **Quick capture.** The + key (or the widget, `ombremote://capture`, or Siri) opens one sheet: type, talk, pick a
  photo or scan a document. Dates, times and lengths are read on the phone ("dentist next Tue 3pm", "fix sink
  Saturday 2 hours"). Voice is transcribed on device only; if the iPhone can't, NODA says so instead of uploading.
  Text in photos and scans is recognized and kept with the item. **Brain dump** takes one line per item; sort them
  later with one tap each (Today, Task, Idea, Note, Let go).
- **Morning brief.** Today shows your calendar (read-only), hub events and dated captures in time order, what to
  start with, overdue items, things waiting for your OK and heads-ups. The 7:00 digest carries the same brief.
  Weather isn't included: WeatherKit needs a paid developer account.
- **Evening wrap-up.** From 5 pm: what got done, what's still open (move to tomorrow, next week, drop, or done;
  nothing moves unless you choose), three good things, and the first task for tomorrow, which leads the next brief.
- **Fresh start.** After 3+ days away, overdue items are parked (not deleted) so Today shows only today. Mondays
  and the 1st of the month get a lighter fresh-start note.
- **Siri and Shortcuts.** "Add to NODA", "What's my day in NODA", "Quick capture in NODA" and "Is it safe to
  spend in NODA" (says Money isn't set up yet). To capture from the Share Sheet, make a Shortcut with
  **Add to NODA**, set it to receive text and URLs, and turn on **Show in Share Sheet**.
- **Widgets.** `OMBRemote-widgets.ipa` adds a Home Screen and Lock Screen launcher for Quick capture. It shows no
  personal data, so it needs no App Group. Use `OMBRemote.ipa` if your signer can't sign app extensions. A widget
  that shows your day, and a real Share extension, need a shared App Group, which free sideload signing usually
  strips.

## Bookings (formerly simple_scheduler)

The booking system now runs as the `bookings` module on $ØMB Home: the database, open-slot rules, Stripe checkout and
webhook, client email (Postmark), SMS (Twilio), Google Calendar and the 24-hour and 1-hour reminders. NODA is the
admin side. Anything that emails or texts a client (confirm, complete, cancel, move, book a client) goes through
the action gate like every other outbound action, and cancelling asks first. New bookings arrive as notifications
in the next digest; today's sessions show in the morning brief. Payment keys never touch the phone.

## Fitness

The plan is made and kept, encrypted, on $ØMB Home (`backend/fitness`). NODA reads `GET /api/v1/fitness/phone` every ten
minutes while it's open and in background refresh, and sets the next week of meal and workout alerts on the iPhone itself,
so they go off when the hub is off. Logging a meal takes its alert away. The first meal and the workout are in the morning
brief. Meals, sets and weights go straight to the hub and are never written to the activity log. The day's plan is
cached with the same file protection as everything else. Alerts can be turned off on the Fitness screen. A hub without
the fitness module just shows a note.

## Face ID passkeys

The first time you open the app after signing in, it offers to switch to Face ID sign-in. One Face ID check makes
a P-256 key for each server inside the iPhone's Secure Enclave and registers only the public half with that server
(`/api/v1/auth/passkeys`, in the Vault backend). From then on, when a session ends the sign-in screen asks for
Face ID instead of a password: the server sends a single-use, 2-minute challenge, and the phone signs it together
with the server's host name, so a signature can't be replayed or used against another server.

- The private key can't leave the phone, isn't in iCloud or backups, and needs Face ID or the passcode for every use.
- Your password still works as a fallback ("Use password instead"), for example on a new phone.
- Settings shows each server's passkey and can remove it (on the server too).
- These aren't iCloud-synced passkeys: those need a paid Apple developer team and Associated Domains, which a
  sideloaded app can't have. The protection is the same, but each iPhone gets its own key.

## How it connects

- **Tailscale is built in.** The app embeds [TailscaleKit](https://github.com/tailscale/libtailscale) (Tailscale's
  userspace library, BSD-3-Clause), built from source by CI at a pinned commit. Only NODA's own requests to
  `*.ts.net` and `100.64.0.0/10` addresses go through it. It isn't a VPN, needs no paid Apple account, and doesn't
  touch the rest of the iPhone. If you also run the Tailscale app, that's fine; NODA still uses its own connection.
- **No Tailscale key in the app.** You sign in once in an in-app browser on Tailscale's own page. The node's
  identity is kept in Application Support, out of iCloud and backups, readable only after the first unlock. Log
  upload to Tailscale is turned off. Settings → Tailscale → "Disconnect this iPhone" deletes it; remove
  `omb-remote` in the Tailscale admin console too.
- If iOS reclaims the node's local proxy while the app is suspended, the app notices on return and restarts the
  node from its saved identity, with no new sign-in.
- It talks to the existing JWT API: `/api/v1/auth/*`, `/api/v1/smarthome/*`, `/api/v1/dashboard/overview`,
  `/api/v1/notifications`, `/api/v1/sync/*`, `/api/v1/remote/config`. Every one of those routes already requires a login. The app
  doesn't use the TV launcher's shared `X-TV-Key` routes.
- Plain `http` is accepted only for `*.ts.net` names and `100.64.0.0/10` addresses (WireGuard already encrypts
  that traffic). Anything else must be `https`; the app refuses to send a password over plain http to the internet.

## Security and privacy

- **No secrets in the repo.** Server addresses come from $ØMB Home at runtime, not from git or the build. CI runs gitleaks over the full git
  history before every build, and `.gitignore` blocks env files, keys and local xcconfigs.
- **Tokens:** the refresh token sits in the Keychain (`AfterFirstUnlockThisDeviceOnly`, not synced, not in
  backups). The access token is memory-only. Passwords are never stored; with Face ID passkeys set up you don't type one at all.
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
| Network flips (Wi-Fi ⇄ cellular) | The built-in Tailscale node reconnects; the LCD shows CONNECTING, then the tailnet address. |
| A retried power command | Power is always sent as explicit on/off, never toggle, so a retry can't flip it back. |

## Crew

Noda coordinates six crew members on the hub. The Glance screen shows them in a row and lights the one on the
current job (read from the job's step, old role words still match).

| Member | Role |
| --- | --- |
| **Noda** | Coordinator |
| **H.E.A.R.T.H.** | Home |
| **C.A.L.L.** | Social |
| **W.A.R.D.** | Security |
| **T.I.N.K.E.R.** | Files |
| **F.O.R.G.E.** | Coder |
| **S.C.O.U.T.** | Research |

## Design system

**Glass look (Dec 2026):** a bright blue backdrop with the app stacked on translucent deep-blue glass panels: rounded tiles, white type, big rounded numerals, orange for "now", colourful squircle keys and a floating dock. Glance opens with a day stack (clock, next event, what's owed, a countdown, keys) and a hub card (devices, lights, Vault, sync, round trip, tasks done).

All tokens live in `App/Core/Theme.swift`, built in OKLCH (the Glance layout before it: a dark slate base, blue for selection and the primary
action, orange for the brand and for "now", gold for attention (overdue is never red), and one colour per kind of
block (calendar indigo, hub violet, bookings amber, tasks teal, approvals orange). A spacing scale, nested radii
computed as inner = outer − padding, a type scale with tabular numbers for anything that changes, the system serif
only for the wordmark, dates and the dial, and one `Icon` table so every symbol has the same weight. Monospace is
only used on the status line. Shared pieces: `StatusRing`, `BlockRow` (`.block(color)`), `TintGroup`, `Pill`,
`Wordmark`. The look follows a cleanroom study of dayGLANCE; no code, fonts, images or colour values were copied.

## Build locally (on a Mac)

```sh
brew install xcodegen
xcodegen generate
open OMBRemote.xcodeproj
```
