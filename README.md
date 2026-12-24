# InviteToCal

A small macOS app. Paste a meeting message copied from WhatsApp, review what it found, and add it to your Mac calendar.

Reading is done on your Mac by Apple's on-device model (Apple Foundation Models). Nothing is sent to a server.

## Requirements

- macOS 26 or later, on Apple silicon
- Apple Intelligence turned on, with the on-device model downloaded (check with `fm models`)
- Swift toolchain (Command Line Tools is enough)

## Build and run

```bash
./build-app.sh
open build/InviteToCal.app
```

The first time you add an invite, macOS asks for calendar access. Allow it.

## How it works

1. The model reads the message and returns each meeting's title, the date as written, times, venue, link, and notes.
2. The date is converted to a calendar date in Swift (`DateResolver`), so the model doesn't do weekday maths.
3. A meeting is kept only if its date text really appears in the message. This stops the model inventing meetings from chit-chat.
4. You check and edit each meeting, then add it to the calendar you pick.

## Project layout

```
Sources/InviteToCal/
  InviteToCalApp.swift   app entry point
  ContentView.swift      window and meeting cards
  InviteModel.swift      state, calendar access, saving events
  InviteReader.swift     the on-device model call and output schema
  DateResolver.swift     "Wednesday, December 30" -> 2026-12-30
Resources/Info.plist     bundle settings (calendar usage text)
samples/                 WhatsApp-style messages for testing
build-app.sh             builds build/InviteToCal.app
```

The output schema is written by hand rather than with `@Generable`, because the macro plugin ships only with full Xcode.

## Test with the samples

Paste the files in `samples/` into the app, or run the reader on them. Expected results:

| File | Expected |
|---|---|
| 01-forwarded-with-link | one meeting, 30 Dec 2026, 12:00–13:00, with venue and link |
| 02-chat-request-with-names | one meeting, tomorrow, 15:30; names in notes |
| 03-not-an-invite | no meetings |
| 04-numbered-two-meetings | two meetings, 25 Dec 2026 |

## Uninstall

Delete the app (`build/InviteToCal.app`) and this folder. Calendar events it added stay in Calendar; delete them there if you want them gone.

## Known limits

- Meetings with no written date are skipped, because the app needs a date.
- "Thursday" on a Thursday means the following Thursday.
- The model can still get titles or venues slightly wrong, so check each card before adding.
