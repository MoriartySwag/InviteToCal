# Architecture

## Overview

```
 clipboard / pasted text
          │
          ▼
 MessageText.clean ── strips "[24/12/2026, 10:12] Name: " prefixes, keeps the last timestamp
          │
          ▼
 InviteReader ── LanguageModelSession (on-device, greedy) → RawRead (hand-written Generable)
          │
          ▼
 Checks.apply ── type override, grounding, merging, titles, end times → ReadResult
          │
          ▼
 MeetingDraft (one per meeting, editable) ── AppModel ── EventMatcher / Clash / Slot
          │
          ▼
 CalendarStore (EventKit) ── add (tagged) / update / delete → UndoRecord
```

Three Swift targets share one library:

| Target | What it is |
|---|---|
| `InviteCore` | Everything that is not UI: reading, parsing, checks, matching, EventKit wrapper |
| `InviteToCal` | The app: one floating panel |
| `reader-eval` | Runs `samples/*.txt` through the model and compares with `*.expected.json` |
| `core-check` | Checks the pure logic without the model or calendar |

## Why the schema is written by hand

Foundation Models normally uses macros:

```swift
@Generable struct Meeting {
    @Guide(description: "...") var title: String
}
```

`@Generable` and `@Guide` are Swift macros. Their compiler plugin (FoundationModelsMacros) ships with Xcode, not with the Command Line Tools, so on this Mac they do not compile. The same goes for `@Observable` and `#Preview`. This is why the app uses `ObservableObject` with `@Published`.

`Generable` itself is an ordinary protocol, so `Schema.swift` conforms to it directly. Each type provides three things:

1. `static var generationSchema`: a `GenerationSchema` built from `GenerationSchema.Property` values. Each has a name, a description the model reads, a type, and optional guides. `messageType` uses `.anyOf(["invite", "reschedule", "cancellation", "other"])`, so the model can only answer one of those four.
2. `init(_ content: GeneratedContent)`: reads each property back with `content.value(String.self, forProperty:)`. Missing strings become `""` rather than failing the whole answer.
3. `var generatedContent`: the reverse, so the type can be shown to the model as an example or written to a transcript.

The macro would generate the same three members. Writing them by hand costs about 80 lines and gains two things: no Xcode dependency, and the descriptions sit in one table (`RawMeeting.fields`), where they are easy to tune.

### Schema shape

```
RawRead
  messageType   "invite" | "reschedule" | "cancellation" | "other"
  meetings      [RawMeeting]

RawMeeting (all String, all copied from the message, empty when not given)
  title, dateText, startText, endText,
  oldDateText, oldStartText,          reschedules only
  venue, link, meetingID, passcode, organiser, participants, agenda
```

The model generates properties in schema order, so `messageType` comes first. Deciding "this is a cancellation" before writing any meeting steers the rest of the answer, and it is the field that fixed "cancellations become new meetings".

Every text field asks the model to **copy** text as written ("3.30pm", "Wednesday, December 30"), not to convert it. Small models are unreliable at weekday arithmetic and 12/24-hour conversion. Copying is easy for them, and Swift does the conversion deterministically:

- `DateResolver`: relative words, then `dd/mm/yyyy` (Indian order), then `NSDataDetector` re-anchored to the reference day. A bare weekday means the next one; a month and day without a year that is more than a week past means next year.
- `TimeParser`: `3.30pm`, `12 PM`, `1530 hrs`, `15:30`, `12 noon`, and the bare start of a range ("3 to 4 pm"). Without am/pm, 8–11 is morning, 12 is noon and 1–7 is afternoon, unless the end of the range says otherwise.

Copying also makes the checks below possible: copied text can be looked for in the message.

The reference day for "today" and "tomorrow" is the last WhatsApp timestamp in the message, if it is within the last 30 days, otherwise today. So a message copied the next morning still means the right day.

## The code checks (`Checks.swift`)

`Checks.apply(raw, message:, today:)` is a pure function. `core-check` tests it with fixed model answers; `reader-eval` tests it with real ones. It runs these steps in order, and every change it makes is added to `notes` (shown in the app as "What the checks changed").

### 1. Message type

The model's `messageType` becomes `new`, `reschedule`, `cancel` or `none`. Clear wording then overrides it, because a missed cancellation is the costliest mistake:

- reschedule words: postponed, rescheduled, preponed, deferred, moved/shifted/changed to, revised date, new date
- cancel words: stands cancelled, is/has been cancelled, called off, will not be held

Reschedule words win over cancel words, since "cancelled and rescheduled to…" is a move. `none` returns no meetings at all, whatever the model listed.

### 2. Grounding: is it really in the message?

For each meeting:

- **Date.** `dateText` is resolved to a calendar date. It is kept if the copied text appears in the message (comparing letters and digits only), or if the message states the same calendar date some other way. To find those, `DateResolver.mentioned` collects every date in the message. Bare times are ignored, because `NSDataDetector` reports "5 pm" as today's date.
- **Start time.** `startText` is parsed. It is kept only if `TimeParser.mentioned(in: message)` contains that time. A time written without am/pm counts both ways here, since this check is about whether a time was written at all, not which half of the day.
- **New meetings** without a grounded date **or** start time are dropped, with a note ("Skipped "Coffee": the time "5 pm" is not in the message"). This is what stops casual chat from producing meetings with invented times.
- **Reschedules** fill gaps from each other:
  - one date in the message and two times ("today's 4 pm call is moved to 5:30 pm") puts both slots on that date;
  - a new time without a new date keeps the old date;
  - a single date and time with no "old" slot is the slot being moved, and the new one is unknown ("postponed, new date to follow");
  - an identical old and new slot means the new one is unknown.
- **Other fields.**
  - Venue, passcode and organiser must appear in the message, or they are cleared.
  - The link must be a web address that appears in the message, so "same Teams link" is cleared.
  - Meeting ID digits must appear.
  - Each participant name must appear; the others are dropped.
  - A venue that is a Teams time-zone label ("(UTC+05:30) Chennai, Kolkata, …") is cleared.

If the type is reschedule or cancel and the model returned no meeting, one is built from the dates and times written in the message, in order: first is the old slot, second the new.

An agenda whose words are mostly not in the message is cleared (same test as titles below). The model once filled it with its own instructions ("Respond using the following JSON format…"), which would have gone into the event's notes.

A new meeting with a time but no date from the model, in a message that names exactly one date, gets that date. The model sometimes leaves the date empty for "today at 12:34 PM" (sample 17). This is not done for reschedules, where an empty new date means "to be announced" (sample 10).

### 3. End times

No end time means start + 1 hour, with `endGuessed = true` so the UI can say so. An end before the start ("11 – 1") moves to the afternoon if that fits; otherwise it falls back to 1 hour.

### 4. Merging

Meetings of the same kind on the same date are merged when:

- they have the same start (and old start), or
- one starts inside another's time, or
- the message has an "Agenda" / "Programme" heading, and one meeting's time is written below it while the other's is above.

A merged meeting keeps the stronger title. The other titles go into its agenda, it takes the widest end time, and it fills empty fields from the others. This is what fixed "an invite with four agenda items became four meetings". Two real meetings in one message stay separate because their times differ and do not overlap.

### 5. Titles

First, dates, times and "today's" are removed from titles ("4 pm call with Northwind" becomes "Call with Northwind"), and the first letter is capitalised.

A title is **weak** if it is empty, or if nothing is left once month and weekday names, numbers and filler words ("meeting", "on", "at", "invite", "sir", …) are removed. So "Meeting on 12/01/2027" is weak, and "Meeting with Acme.AI" is not.

A title is **not grounded** if fewer than half of its meaningful words (three letters or more, not filler) appear in the message; a word also counts if the message has its first five letters. The small model sometimes returns the example title from its instructions ("Review of data policy draft") for a message about something else. It happened with sample 07 once its subject was renamed, and this check catches it. Genuine titles copy the message's words, so they pass.

A weak or ungrounded title is replaced, in order of preference, by:

1. for several meetings, the line holding that meeting's time, minus the date and time;
2. a `Subject:` / `Sub:` / `Topic:` / `Title:` line;
3. the first line that is not a greeting ("Dear all"), a label line ("Venue: …", "Date: …"), a link, or itself weak. A sentence is cut before its first verb ("scheduled", "has been", "is postponed", …) and tidied like other titles: "The review meeting on Privacy Rules implementation scheduled for … has been postponed" becomes "Review meeting on Privacy Rules implementation".

### 6. Single meeting extras

With exactly one meeting, a missed meeting link (Google Meet, Zoom, Teams, Webex and similar), "Meeting ID: …" or "Passcode: …" is picked up from the text.

## Calendar layer

`CalendarStore` wraps `EKEventStore`. It needs full calendar access (`NSCalendarsFullAccessUsageDescription`).

- **Tag.** `add` appends "Added by InviteToCal" to the notes (`Tag.add`, added once only) and a 15-minute alert.
- **Snapshots.** Events are read into `EventSnapshot`, a plain struct, so the matching and clash logic can be tested without EventKit. An occurrence's id is `eventIdentifier@start`, because repeating events share one `eventIdentifier`. `find` locates the exact occurrence again before changing it.
- **Matching** (`EventMatcher.candidates`). Searches from 7 days before to 60 days after the date in the message (or today), and skips all-day events. The score:

  | Part | Points |
  |---|---|
  | title similarity × 50 | up to 50 |
  | same day | +30 |
  | 1–2 days away | +12 |
  | 3–7 days away | +5 |
  | same start time | +15 |
  | within 30 min | +6 |
  | tagged "Added by InviteToCal" | +10 |

  Title similarity is the share of significant words in common, out of the shorter title. Stopwords like "meeting" and "call" are ignored; a plural "s" is dropped; words that share their first five letters count as the same. An event needs a similarity of at least 0.25, or the exact date and time, to be offered at all. The top five are shown.
- **Reschedule slot** (`Slot.rescheduled`). The message's new date and time, with anything missing taken from the existing event: day, time, length.
- **Clash** (`Clash.find`). Timed events that overlap. Touching edges do not count. The event being moved is ignored.
- **Undo.** Every change returns an `UndoRecord` holding a snapshot:
  - *added*: undo removes the event.
  - *updated*: undo restores the old title, times, venue and link.
  - *deleted*: EventKit cannot undelete, so undo saves a new event with the same details and alerts. Attendees and repeat rules are lost; the user guide says so.

## App structure

- `AppModel` (`ObservableObject`, a single shared instance): the pasted message, the `MeetingDraft`s, the calendar list, Find Event state, the status line and the last `UndoRecord`. It also caches one day of events per date, and clears the cache on `EKEventStoreChanged`.
- `MeetingDraft` (`ObservableObject`): one meeting being edited. It keeps the original `ReadMeeting`, including the copied text used for highlighting, plus the matches and the chosen target event. It tracks whether the user has moved the slot, so picking another target doesn't overwrite their edit.
- **Two panels, no windows** (`QuickPanel.swift`, mockup D; `MenuBarCalendar.swift`, layout B). There is no window or Dock icon (`LSUIElement`, `.accessory`); the SwiftUI `App` has only an empty `Settings` scene, which is never shown. An earlier version had a main window (mockup C) with a day view; it was removed at the user's request. Opening one panel closes the other; the paste box keeps an unfinished meeting when it is hidden this way.
  - `QuickPanelController` owns a borderless floating `NSPanel` with a rounded material background. It hides when the app is deactivated.
  - **Sizing.** SwiftUI does not size the window (`sizingOptions = []`). `PanelRoot` lays the content out at its natural height (`fixedSize`), reports it with `onGeometryChange`, and `fit(height:)` resizes the panel on the next main-loop turn, keeping the top edge. With `.preferredContentSize`, `NSHostingView.updateAnimatedWindowSize` resized the borderless window from inside its own layout pass; AppKit re-entered layout until the stack overflowed in `NSISEngine` (SIGSEGV). It happened on ⌘E in the release app and, before the details height was capped, in snapshots. Every crash report had `updateAnimatedWindowSize` on the stack.
  - **Coming back.** `close()` and `applicationDidResignActive` record when the panel was hidden. `reopen()` (Spotlight on a running app) shows the panel unchanged if it was hidden less than `keepFor` (5 minutes) ago and `hasUnfinishedWork` (paste text, a read in progress, a draft without `done`, or Find); otherwise `showPasteBox()`.
  - `PanelState.mode` is `paste`, `result` or `find`. The result view is a header, label/value rows and a footer of key hints. Return triggers a hidden default button; for cancellations the first Return arms the delete and the second does it, so no dialog is needed.
  - ⌘E shows the detail rows and the highlighted message (`highlighted()` in `Helpers.swift`: each copied string is found in the original message with `MessageText.locate`, ignoring case and runs of spaces, and coloured in an `AttributedString`). These sit in a `ScrollView` capped at 300 pt. Without the cap, a long message made the panel taller than the screen; AppKit then moved the window, SwiftUI resized it, and the loop overflowed the stack inside Auto Layout (`NSISEngine`, SIGSEGV).
  - The target menu (Moves / Deletes) lists `draft.matches` and **Search Calendar…**, which opens Find in picking mode: the chosen event becomes the draft's target.
  - The ⋯ menu holds what the menu bar used to: paste another, Find, Undo, calendar for new meetings, Launch at Login, Quit.
  - All colours are system colours, or come from `Palette` with separate light and dark values, so both appearances work.
- **Spotlight** opens the paste box. Real Spotlight actions are App Intents, which need `appintentsmetadataprocessor` at build time to write the intents metadata. That tool ships only with Xcode (the Command Line Tools have only its build spec), so the app uses launching instead:
  - `applicationShouldHandleReopen` (the app is already running) calls `QuickPanelController.reopen()`;
  - a cold launch does the same, unless the launch Apple event carries `keyAELaunchedAsLogInItem` (started at login: stay hidden).
- **Paste box** (`PasteBox`): a plain text field. A change of more than 15 characters at once counts as a paste and is read straight away; typed text is read on Return. There used to be a global hotkey (Carbon `RegisterEventHotKey`, ⌃⌥Space); it was removed at the user's request.
- **Hotkey** (`HotKey`): Carbon `RegisterEventHotKey` for ⌃⌥Space, which needs no Accessibility or Input Monitoring permission. It was removed in 2.2 and brought back in 3.0. `QuickPanelController.hotkey()` compares `NSPasteboard.changeCount` with the count at the last read: a new copy is read at once; otherwise the hotkey closes an open panel or calls `reopen()` (five-minute restore, else the paste box).
- **Menu bar calendar** (`MenuBarController`, `CalendarPanelController`, `CalendarPanelView`):
  - An `NSStatusItem` whose image is drawn in code: the short weekday ("TUE") above the day number, with no frame. Normally a template image, so macOS tints it for the menu bar. From 15 minutes before a timed event in the shown calendars until it starts, the weekday is `systemOrange`; a template image can only have one colour, so in that state the image carries its own colours and the number is drawn white or near-black from the status button's `effectiveAppearance`. The 15-second refresh redraws it if the menu bar switches between light and dark.
  - A 15-second `Timer` (on the common run-loop mode, so it fires while menus are open), plus `EKEventStoreChanged`, changes to the shown calendars and wake from sleep, call `refresh()`. It only redraws the image when the day or the orange state changes.
  - The panel is a borderless, **non-activating** `NSPanel` at `.popUpMenu` level under the status item. It is shown with `orderFrontRegardless` + `makeKey` and never activates the app: since macOS 14, `NSApp.activate()` from a status-item click may be refused, and the first version (an activating panel with `hidesOnDeactivate`) was hidden again at once, so clicking the icon showed nothing. It closes on Esc, on losing key, and on any click outside the app (a global mouse-down monitor, removed on close). It is sized like the paste box (`sizingOptions = []`, measured height, `fit(height:)` on the next main-loop turn). The agenda is a `ScrollView` capped at 330 pt.
  - `CalendarState` holds `now` and the selected day; debug snapshots freeze `now`.
  - The week starts on the system's first weekday (`dateInterval(of: .weekOfYear)`).
  - Events come from `AppModel.shownEvents(on:)`: the cached day events (`events(on:)`) filtered by `shownCalendarIDs`. That set is saved in `UserDefaults`; the first time, `defaultShown` picks iCloud calendars with "work" in the title, else any "work" calendar, else all. `CalendarStore.allCalendars()` includes read-only calendars (holidays, subscriptions).
  - Clicking an event calls `openInCalendar`: `ical://ekevent/<calendarItemIdentifier>?method=show&options=more`, with `yyyyMMdd'T'HHmmss'Z'/` (the occurrence start in UTC) before the identifier for a repeating event. This scheme is undocumented; if it fails, Calendar is opened. `EventSnapshot.itemID` carries the identifier.
  - **Join** looks for a Meet, Zoom, Teams, Webex, GoToMeeting or Whereby link in the event's URL, venue and notes, and is shown only for events in progress or starting within 15 minutes.
- **Meeting alerts** (`MeetingAlerts.swift`): the app's own banners, chosen over `UNUserNotificationCenter` so they match the app.
  - `AlertCenter` checks every 5 seconds, and on `EKEventStoreChanged`, wake and the ⋯ toggle. For timed events today and tomorrow in the shown calendars, it raises `soon` when the start is 0–5 minutes away and `start` when the meeting began less than 10 minutes ago and `joinLink(for:)` finds a video link. A `start` alert replaces that meeting's `soon` alert.
  - Raised alerts are remembered by `EventSnapshot.id` (event plus start time) in `UserDefaults` for two days, so a relaunch does not repeat them and a moved meeting alerts again. `soon` banners hide after 20 s unless the pointer is over them; alerts for deleted or moved events, or with the toggle off, are removed.
  - `AlertPanelController`: a borderless, non-activating `NSPanel` at `.statusBar` level, top right, on all spaces including full-screen ones. It is ordered front without becoming key, so it never takes typing. `FirstClickHostingView` accepts the first click, so a button works on an inactive panel. Join and the links draw their own colours, because system link and prominent styles turn grey in a window that is not key.
  - No Focus or Do Not Disturb check: `INFocusStatusCenter` needs the Communication Notifications entitlement (not available to an ad-hoc build), and `~/Library/DoNotDisturb` needs Full Disk Access.
- **⋯ menu** (`MoreMenu`): shared by both panels.
- **Launch at login** (`LoginItem`): `SMAppService.mainApp`. It is registered on first run and toggled from the ⋯ menu.

## On-device model notes

- `GenerationOptions(samplingMode: .greedy)`, so the same message gives the same answer. That keeps the eval stable.
- The instructions and schema descriptions are kept short to leave room for long messages in the model's small context window. A too-long message gives a plain-words error.
- The answer is capped at 1,500 tokens. Greedy decoding can loop inside a free-text field until the 8,192-token context is full (sample 17 did, in the agenda, and took minutes to fail). If a message under 6,000 characters exceeds the context, or a call fails briefly, the second try uses seeded sampling (`.random(top: 20, seed: 7)`, temperature 0.3): repeatable, but able to leave a loop. Guardrail and language errors are not retried; a genuinely long message is reported as too long.
- A failed call is retried once after 0.7 s, as above. On an 8 GB Mac the model occasionally fails briefly when memory is tight.
- `prewarm()` runs at launch, but not while a read is in progress.

## App icon

`scripts/make-icon.swift` draws the icon in code and writes `Resources/AppIcon.icns` (with `iconutil`) and a preview, `docs/icon.png`. The design is a calendar card shaped like a chat bubble, with one day checked, on a blue squircle using Apple's 1024 grid (824 pt shape, 100 pt margin). `build-app.sh` copies the `.icns` into the bundle; `CFBundleIconFile` points at it. Run `swift scripts/make-icon.swift` after changing the design.

## Debug snapshot mode

Debug builds only (`#if DEBUG`), never in `build/InviteToCal.app`. Setting `INVITETOCAL_SNAPSHOT=/path/out.png` makes the app render the panel to a PNG and quit. With `INVITETOCAL_SAMPLE=/path/sample.txt` it first reads the sample with the real model, against made-up events (no calendar access, and the clipboard isn't touched); without it, the empty paste box is drawn.

`INVITETOCAL_ALERT=1` renders the alert banners ("now" fixed at Mon 28 Dec 2026 2:56 PM); `INVITETOCAL_ALERT=timeline` instead steps a fake clock through the afternoon and prints which banners show at each step. `INVITETOCAL_CALENDAR=1` renders the menu bar calendar instead, with "now" fixed at Mon 28 Dec 2026 2:48 PM; `INVITETOCAL_ICONS=/dir` also writes both menu bar icons as PNGs. `INVITETOCAL_DETAILS=1` shows all details (⌘E). `INVITETOCAL_TOGGLE=n` presses ⌘E n times, animated like the key. `INVITETOCAL_TOP=points` moves the panel low on the screen first. `INVITETOCAL_REOPEN=1` closes and reopens the panel after reading. `INVITETOCAL_FIND=text` opens Find Event with that text and the first result open. `INVITETOCAL_APPEARANCE=light|dark` forces the appearance. See [TESTING.md](TESTING.md).
