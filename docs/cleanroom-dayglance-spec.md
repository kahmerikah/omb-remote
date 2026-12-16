# Cleanroom spec: dayGLANCE → NODA

**Source studied:** [krelltunez/dayGLANCE](https://github.com/krelltunez/dayGLANCE) (MIT, 208 stars, the most
starred repository named "dayglance"), read at its default branch on 16 Dec 2026: README, screenshots and docs only.

**Cleanroom rule.** Part 1 describes what dayGLANCE *does* and how it *looks*, in our own words. Part 2 maps that onto
NODA. The NODA code was written from this document alone: no dayGLANCE source, strings, icons, fonts (it ships Lora),
images, colour values or wordmark were copied. dayGLANCE is MIT licensed, so even copying would be allowed with the
notice kept; we didn't need to, and NODA's README credits it as the design inspiration.

---

## Part 1. What dayGLANCE is

A privacy-first day planner ("your day, at a glance"). Web app wrapped natively for iOS, Android and desktop. Data
stays on the device unless you choose a sync target.

### 1.1 Look

- **Dark slate base.** A deep blue-grey background, slightly lighter cards, hairline borders. No shadows for depth.
- **Two-tone serif wordmark.** A lowercase light serif word next to a bold, all-caps serif word in brand orange.
  Centred at the top of the phone layout. Marketing type uses the same serif, with italics in orange for emphasis.
- **Brand orange marks "now".** The current-time line on the timeline and the dial's sweep hand are orange; the
  "Now: …" banner over the timeline has an orange dot.
- **Blue is selection.** The selected tab, "In progress" text and the primary + button are blue.
- **Colour per block.** Every task is a saturated colour block (indigo, teal, red, blue, green, orange, violet).
  In list views a block shows as a coloured bar on its left edge rather than a filled card.
- **Inline tags.** `#work`, `#health` sit after the title in bold italic, dimmer than the title.
- **System sans for everything else**, tabular figures for times and counts.

### 1.2 Phone layout

- Header: wordmark centred, a dial button top right.
- Bottom tab bar, five tabs with icon over label (GLANCE, Timeline, inbox, Goals, Settings). The selected tab is
  tinted blue. Counts sit in small blue badges on the icon's top right.
- Floating round buttons on the lower right: an add (+) button, and above it a frames/grid button; a notes button
  floats bottom left. Scroll-to-top / collapse buttons appear as needed.

### 1.3 The Glance panel (home)

Top to bottom:

1. Search field with filter, voice and "ahead" (telescope) buttons.
2. **Habit rings.** A row of circular progress rings, each with an icon in the middle and `done/goal` under it. A
   finished ring gets a small check badge. Rings page sideways (page dots under them). One tap adds one.
3. **Today's agenda as blocks.** Each item: coloured left bar, bold title, inline `#tag`, then a time range and a
   relative phrase ("11:00 AM – 12:30 PM, In progress", "4:00 PM – 4:30 PM, in 280 min."). The running item says
   *In progress* in blue and shows a target icon that starts Focus Mode. Chips under the time name the project.
4. **Frames.** Windows reserved for a kind of work ("Focus Time 2:00–4:00") are tinted panels with a small grid
   icon, a title, the window's range, and an "Nm available" pill. Blocks that fall inside sit nested in the panel.
5. **Routines.** A labelled section of small teal pills, each "time  name".
6. **GLANCEahead.** After 7 pm, or once today's agenda is clear, the panel turns to tomorrow: the day label, first
   start time, task and event counts, deadlines in orange, total committed hours, or "nothing planned".
7. **Overdue / missed.** Overdue items list with a way to log them as missed.

### 1.4 Day Dial

A full-screen 24-hour instrument:

- Midnight at the top, noon at the bottom, hour ticks round the rim with labels every 3 hours.
- The day's blocks are arcs on a ring, each in its block colour, lanes split where blocks overlap.
- Current time is one orange sweep line with a dot on the ring.
- Centre: current time, weekday in spaced small caps with ‹ › to change day, the date large in serif, a hairline,
  then the running block's title, tag, and "until 12:30 PM · 1h 10m left".
- Four corner "complications" (watch-style subdials): counts such as Inbox and Deadlines, a Done ring weighted by
  minutes, a project's progress. They open a sheet listing what they count.
- A summary strip at the bottom: effort, restore, sleep, unblocked (free) time, focus, routines.
- Optional layers: sunrise/sunset, daylight band, moon, weather. Swipe or arrow keys change day; it returns to
  today when idle. An ambient mode hides the controls.

### 1.5 Behaviour worth keeping

- **Glanceable first.** The home screen answers "what now, what next, how much is left" without scrolling.
- **Relative time on every row**, in minutes until a block starts or how long it has left.
- **Free time is a first-class number** ("2h 15m unblocked").
- **Focus only when it's worth it** (dayGLANCE needs 45+ minutes left in the current stretch).
- **Nothing is lost.** Missed or dropped items are recorded, not silently deleted.
- **Calm.** Overdue is shown in orange, not red; red is for real errors.

---

## Part 2. NODA mapped onto it

NODA is the phone side of Noda, the home assistant on the PS4 hub. Its job differs from a planner (approvals,
replies, devices, Vault), but its home screen has the same question to answer: *what needs me now, and what's next?*

| dayGLANCE idea | NODA version |
| --- | --- |
| Wordmark, dial button in header | Serif "no**DA**" wordmark (orange half), Settings on the left, Dial on the right |
| Five-tab bar, blue selection, badges | Glance · Noda · Home · Vault tabs plus a raised + capture button; badges for approvals, Vault unread |
| Habit rings | **Status rings**: OKs waiting, replies owed, today's tasks done/total, devices online, Vault read |
| Agenda blocks with left colour bar and relative time | Today's plan (calendar, hub events, bookings, dated captures), coloured by source, "in 40 min" / "In progress · 25m left" |
| Inline `#tag` | Source tag: `#calendar`, `#home`, `#booking`, `#task` |
| Frames (tinted groups) | **Waiting for you**, **Overdue**, **Heads-up** as tinted panels with an icon header |
| Routines pills | Pills for "to sort", "parked" and "Start with" |
| GLANCEahead | **Tomorrow** card after 7 pm or once today is clear |
| Day Dial | Full-screen **Day Dial** of the plan: 24 h ring, orange now-hand, centre readout, four complications (OKs, replies, done, Vault), free-time strip, swipe between days |
| Crew (new, no dayGLANCE equivalent) | A roster row of the seven crew members, lit when one is on the current job |

The crew, renamed 16 Dec 2026: **Noda** (coordinator), **H.E.A.R.T.H.** (home), **C.A.L.L.** (social),
**W.A.R.D.** (security), **T.I.N.K.E.R.** (files), **F.O.R.G.E.** (coder), **S.C.O.U.T.** (research).

### 2.1 Tokens (our own values)

Built in OKLCH like the previous theme, so the existing screens restyle through the same token names.

| Token | Role | OKLCH |
| --- | --- | --- |
| shell | page | 0.165 0.026 262 |
| lcd | header, tab bar | 0.145 0.022 262 |
| screen | cards | 0.200 0.030 262 |
| panel | fields, tinted groups | 0.235 0.034 262 |
| key | raised rows, keys | 0.270 0.036 262 |
| accent | selection, primary action (blue) | 0.690 0.150 258 |
| now | brand, now-hand, "now" (orange) | 0.745 0.165 58 |
| gold | attention, overdue | 0.820 0.130 85 |
| ok / danger | done / errors | 0.770 0.150 152 · 0.660 0.190 25 |
| block colours | calendar, home, booking, task, approval | indigo 275, violet 305, amber 70, teal 185, orange 45 |

Type: system sans with tabular figures; the system serif (New York, built into iOS, no web fonts) for the wordmark,
the dial's date and section-sized headlines only.

### 2.2 Out of scope for this pass

Search, habits, focus timer UI, weather/sun/moon layers on the dial, and the widget redesign. The screens behind
Home and Vault keep their content; they pick up the new tokens and the underline section tabs.
