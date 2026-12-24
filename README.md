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
Sources/InviteCore/      shared by the app and the test tools
  InviteReader.swift     the on-device model call
  Schema.swift           hand-written Generable output schema
  Checks.swift           code checks on the model's answer
  DateResolver.swift     "Wednesday, December 30" -> 2026-12-30
  TimeParser.swift       "3.30pm", "1530 hrs" -> 15:30
  MessageText.swift      WhatsApp prefixes, text matching
Sources/reader-eval/     runs samples against expected results
Sources/core-check/      fast checks of the pure logic
Resources/Info.plist     bundle settings (calendar usage text)
samples/                 WhatsApp-style messages for testing
build-app.sh             builds build/InviteToCal.app
```

The output schema is written by hand rather than with `@Generable`, because the macro plugin ships only with full Xcode.

## Test with the samples

```bash
swift run core-check     # pure logic: dates, times, the code checks (no model)
swift run reader-eval    # every samples/*.txt through the model, compared with samples/*.expected.json
```

`reader-eval --raw` also prints the model's answer before the checks. `reader-eval 07 cancel` runs only matching samples.

## Uninstall

Delete the app (`build/InviteToCal.app`) and this folder. Calendar events it added stay in Calendar; delete them there if you want them gone.

## Known limits

- Meetings with no written date are skipped, because the app needs a date.
- "Thursday" on a Thursday means the following Thursday.
- The model can still get titles or venues slightly wrong, so check each card before adding.
