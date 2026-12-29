# InviteToCal

A small macOS menu bar app. Copy a work meeting message from WhatsApp, press **⌃⌥Space**, check what it found, press **Return**. The meeting is in your calendar. The menu bar icon shows the weekday and date, its weekday turns orange 15 minutes before a meeting, and opens a week strip with today's and tomorrow's events. A banner appears 5 minutes before each meeting, and at the start of an online one with a Join button.

It also handles messages that move or cancel a meeting: it finds the event you already have, shows the old and new time, and updates or deletes it when you say so.

- Reading is done by Apple's on-device model (Foundation Models). Nothing leaves the Mac.
- Nothing is saved until you click Add, Update or Delete. Every change can be undone.
- Every event the app creates has the line "Added by InviteToCal" in its notes.

## Requirements

- macOS 26 or later on Apple silicon (built and tested on macOS 27.4, M2, 8 GB)
- Apple Intelligence turned on, with the on-device model downloaded. `fm models` should list `system (AFM 3 Core)`.
- Swift toolchain. The Command Line Tools are enough; Xcode is not needed.

## Build and run

```bash
./build-app.sh
open build/InviteToCal.app
```

On first run:

1. The paste box opens in the upper part of the screen, and a calendar icon with today's date appears in the menu bar.
2. macOS asks for calendar access. Allow it.
3. The app registers itself to launch at login. Turn this off in the ⋯ menu if you prefer.

There is no window or Dock icon. See [docs/USER_GUIDE.md](docs/USER_GUIDE.md).

## Ways in

| How | What happens |
|---|---|
| ⌃⌥Space anywhere | Reads the clipboard at once (the main way in) |
| ⌘Space, type "InviteToCal", Return | The paste box; ⌘V reads the message at once |
| Menu bar calendar icon | Week strip, today's and tomorrow's events; click one to open it in Calendar |
| ⌘E in the box | All fields, and the message with the parts used highlighted |
| ⌘F | Find any event, edit or delete it |
| ⋯ | Calendar for new meetings, calendars in the menu bar, Undo, Launch at Login, Quit |

## Tests

```bash
swift run core-check     # 75 checks of dates, times, code checks, matching, clashes (no model, no calendar)
swift run reader-eval    # 17 sample messages through the on-device model, compared with expected results
```

Details in [docs/TESTING.md](docs/TESTING.md).

## Project layout

```
Sources/InviteCore/        shared by the app and the test tools; no UI
  InviteReader.swift       the on-device model call, with one retry
  Schema.swift             hand-written Generable output schema (no macros)
  Checks.swift             code checks on the model's answer
  DateResolver.swift       "Wednesday, December 30", "25/12/2026", "tomorrow" -> 2026-12-30
  TimeParser.swift         "3.30pm", "1530 hrs", "10 to 11 am" -> 15:30
  MessageText.swift        WhatsApp prefixes, text matching, links
  Meeting.swift            output types
  EventMatching.swift      tag, matching existing events, clashes, reschedule slots
  CalendarStore.swift      EventKit: add, update, delete, undo, search
Sources/InviteToCal/       the app (SwiftUI + a little AppKit)
Sources/reader-eval/       sample runner
Sources/core-check/        logic checks
samples/                   16 messages with .expected.json files
docs/                      user guide, architecture, testing
Resources/                 Info.plist and AppIcon.icns
scripts/make-icon.swift    draws the app icon
build-app.sh               builds build/InviteToCal.app with an ad-hoc signature
```

How it works, and why the schema is written by hand: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Uninstall

1. Open the box, ⋯ > turn off **Launch at Login** (or remove it in System Settings > General > Login Items).
2. ⋯ > **Quit InviteToCal** (or ⌘Q).
3. Delete this folder.

Events the app added stay in your calendar. To find them, search Calendar for "Added by InviteToCal".

## Known limits

- A new meeting needs a written date and start time. Without both, it is skipped and the app says why.
- English work messages only.
- Undoing a delete puts back a new single event with the same title, time, place, notes, link and alerts. Invitees, attachments and repeat rules are not restored.
- Changes to a repeating event apply to that one occurrence.
- Updating an event you were invited to (rather than organised) may only change your copy, depending on the calendar service. Attendees are not notified.
- The box hides when you click another app. Opening it again within five minutes brings back an unfinished meeting; after that you get an empty paste box (⌘N gives one at any time).
- There is no day view any more; a clash with an existing event is shown as a line under the fields.
- The app is signed ad hoc. After a rebuild, macOS may ask for calendar access again.
- The login item points at `build/InviteToCal.app`. If you move the app, turn Launch at Login off and on again.
- Spotlight opens the app, and the app shows the paste box. A real Spotlight action (typing the message into Spotlight itself) needs App Intents, whose build step (`appintentsmetadataprocessor`) ships only with Xcode.
- Opening the app at login shows only the menu bar icon (it checks the launch event); every other launch shows the paste box.
- ⌃⌥Space uses Carbon's `RegisterEventHotKey`, which needs no Accessibility permission. If another app (for example a shortcut manager) already owns ⌃⌥Space, the ⋯ menu says so.
- Meeting alerts are the app's own banners, not macOS notifications, so they look like the app. They do not follow Focus or Do Not Disturb and are not kept in Notification Center: reading the Focus state needs a signed entitlement or Full Disk Access. Turn them off in ⋯ › Meeting Alerts.
- The menu bar icon checks every 15 seconds, so the weekday turns orange up to 15 seconds after the 15-minute mark.
- Clicking an event opens it with Calendar's `ical://ekevent/` link. That link is not documented by Apple; if Calendar ignores it, Calendar opens without the event.
