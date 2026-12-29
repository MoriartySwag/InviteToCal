# Testing

There are three automated layers and a short manual checklist for what touches your real calendar.

## 1. `core-check`: pure logic

```bash
swift run core-check
```

No model and no calendar access. It takes about a second and exits 1 on any failure. It covers:

- `TimeParser`: am/pm forms, dotted times, "1530 hrs", "12 noon", ranges, bare hours, and things that are not times (dates like 12.01.2027, meeting IDs, room numbers)
- `DateResolver`: weekday + month, dd/mm/yyyy, relative words, January without a year rolling to next year, bare weekdays, bare times not counted as dates
- `MessageText.clean`: WhatsApp prefixes and timestamps
- weak-title detection
- `Checks.apply` on fixed model answers:
  - invented times and dates are dropped
  - agenda items at the same time are merged
  - agenda time slots inside a meeting are merged
  - two real meetings stay separate
  - a weak title is replaced from the Topic line
  - the default end is one hour
  - "stands cancelled" overrides the model
  - an invented venue is cleared
  - a phrase is not a link
  - a time-only reschedule stays on the one date written
- calendar logic on plain `EventSnapshot` data:
  - matching ranks title + day + time + tag; all-day events are skipped; the exact slot matches even with a different title
  - clashes: touching edges don't count, and the moved event is ignored
  - the tag is added once
  - reschedule slots keep the time, day or length the message leaves out

Result at the time of writing: **65/65 passed**.

## 2. `reader-eval`: the real model on sample messages

```bash
swift run reader-eval                  # all samples
swift run reader-eval 07 cancel        # only files whose name contains "07" or "cancel"
swift run reader-eval --raw            # also print the model's own answer before the checks
swift run reader-eval --today 2026-12-24
```

Each `samples/NN-name.txt` has a `samples/NN-name.expected.json`. "Today" defaults to 2026-12-24 (a Thursday), so relative dates in the samples stay fixed. A failing sample prints what differed, the meetings found, and the notes from the checks.

### Expected file format

```json
{ "kind": "new",
  "meetings": [ { "title": ["acme"], "date": "2026-12-30", "start": "12:00", "end": "13:00",
                  "venue": ["room 4"], "link": "https://meet.google.com/abc-defg-hij" } ] }
```

- `kind`: `new`, `reschedule`, `cancel` or `none`, or a list of allowed kinds.
- Meeting keys are optional, and only the keys you give are checked: `title`, `date`, `start`, `end`, `oldDate`, `oldStart`, `venue`, `link`, `meetingID`, `passcode`, `organiser`, `participants`, `agenda`.
- A **string** must match exactly. `""` means the field must be empty. `meetingID` compares digits only.
- A **list** means each word must appear in the field, ignoring case. Use this for titles and venues, where the exact wording may vary.
- Meetings are compared in date and time order, and the count must match.

### The samples

| # | What it tests | Expected |
|---|---|---|
| 01 | Forwarded invite with timestamp, bold title, time range, link | new, 30 Dec 12:00–13:00 |
| 02 | Chat request with "tomorrow", names on a second line | new, 25 Dec 15:30–16:30, participants |
| 03 | Small talk | none |
| 04 | Two numbered meetings, same day | 2 × new |
| 05 | Structured notice with Subject, Date, Time, Venue, 4-item agenda | 1 meeting, not 4 |
| 06 | Workshop with a timed agenda (10:00–10:15 …) | 1 meeting, 10:00–12:30 |
| 07 | Postponed to a new date | reschedule, 28 Dec → 4 Jan |
| 08 | Time-only move ("today's 4 pm call is moved to 5:30 pm") | reschedule, same day |
| 09 | "stands cancelled" | cancel |
| 10 | Postponed, new date to follow | reschedule, new slot empty |
| 11 | Casual chat mentioning "next week" | none |
| 12 | Casual chat with times (9:30, 5 pm) | none |
| 13 | No end time, Zoom link, ID, passcode | new, 14:30–15:30 |
| 14 | Teams invite with organiser, time-zone line | new, venue empty (time-zone label cleared) |
| 15 | Weak title "Meeting on 12/01/2027", Topic line below | title from Topic, 12 Jan |
| 16 | Week schedule, three meetings on three days | 3 × new |
| 17 | "today at 12:34 PM" with a WhatsApp timestamp; the model may leave the date empty | new, 24 Dec 12:34–13:34 |

Result at the time of writing: **16/16 passed**, about 55 seconds on an M2 with 8 GB.

The model passed most samples even before the checks touched them. The checks matter where it slips: 08 (dates), 14 (venue), and the title polish. `core-check` exercises every check directly with fixed model answers, so a regression in a check shows up even when the model happens to get a sample right.

### Adding a sample

1. Save the message as `samples/17-something.txt`, exactly as copied from WhatsApp.
2. Run `swift run reader-eval 17 --raw` to see what the model and checks produce.
3. Write `samples/17-something.expected.json` with what **should** come out, not what does.
4. If it fails, decide whether to fix the instructions, a schema description, or a check. Then run the full eval again, since a prompt change can break other samples.

## 3. UI snapshots (debug builds)

```bash
swift build
INVITETOCAL_SNAPSHOT=/tmp/paste.png .build/debug/InviteToCal
INVITETOCAL_SNAPSHOT=/tmp/new.png INVITETOCAL_SAMPLE=samples/13-missing-end-time.txt .build/debug/InviteToCal
INVITETOCAL_SNAPSHOT=/tmp/details.png INVITETOCAL_DETAILS=1 INVITETOCAL_SAMPLE=samples/06-agenda-with-times.txt .build/debug/InviteToCal
INVITETOCAL_SNAPSHOT=/tmp/find.png INVITETOCAL_FIND=privacy .build/debug/InviteToCal
```

Add `INVITETOCAL_APPEARANCE=light` or `=dark` to check both appearances. Regression runs for the ⌘E crash; each should exit 0:

```bash
INVITETOCAL_SNAPSHOT=/tmp/t.png INVITETOCAL_TOGGLE=9 INVITETOCAL_SAMPLE=samples/16-week-schedule.txt .build/debug/InviteToCal
INVITETOCAL_SNAPSHOT=/tmp/t.png INVITETOCAL_TOP=250 INVITETOCAL_TOGGLE=5 INVITETOCAL_SAMPLE=samples/01-forwarded-with-link.txt .build/debug/InviteToCal
INVITETOCAL_SNAPSHOT=/tmp/t.png INVITETOCAL_DETAILS=1 INVITETOCAL_SAMPLE=samples/06-agenda-with-times.txt .build/debug/InviteToCal
```

`INVITETOCAL_REOPEN=1` closes and reopens the panel after reading; the snapshot should still show the meeting.

Menu bar calendar and icons ("now" is fixed at Mon 28 Dec 2026 2:48 PM, 12 minutes before a meeting with a Meet link):

```bash
INVITETOCAL_SNAPSHOT=/tmp/cal.png INVITETOCAL_CALENDAR=1 INVITETOCAL_ICONS=/tmp .build/debug/InviteToCal
```

`INVITETOCAL_CLICKTEST=1` (normal launch, no snapshot) clicks the menu bar icon after two seconds and logs whether the panel is visible and key; add `INVITETOCAL_CLICKTEST_PNG=/tmp/click.png` to save it. Expect `visible=1 … key=1`.

Meeting alerts:

```bash
INVITETOCAL_SNAPSHOT=/tmp/alert.png INVITETOCAL_ALERT=1 .build/debug/InviteToCal
INVITETOCAL_SNAPSHOT=/dev/null INVITETOCAL_ALERT=timeline .build/debug/InviteToCal
```

The timeline should show: `soon:Vendor demo` only at 13:55:05 (gone 20 s later, no start alert at 14:00 because it has no link); `soon:Weekly review` at 14:50; at 14:55 its `start` alert plus `soon:Review of Privacy Rules`; both `start` alerts at 15:00–15:04; the 14:55 one gone at 15:05:30 and the 15:00 one at 15:10:30; and a deleted meeting's banner removed.

Check: past events faded, "now" on the 2 PM event, the 3 PM event tinted with "in 12 min" and Join, the all-day line, the list scrolling at the bottom, and `/tmp/icon-normal.png`, `/tmp/icon-soon-light.png` and `/tmp/icon-soon-dark.png` (the icons on a light or dark menu bar colour).

These read the sample with the real model against made-up events (in `DebugSnapshot.swift`), render the panel to a PNG and quit. They need no calendar access and don't touch the clipboard. The panel appears briefly.

## 4. Manual checklist (real calendar)

The EventKit calls (add, update, delete, undo, search) are not run automatically, because that would write to your calendars. Use a spare calendar for this list:

1. Copy sample 13, ⌘Space, "InviteToCal", Return. The paste box shows; ⌘V reads at once. Focus starts on the date; Tab moves through the fields; Return adds. The event appears in Calendar with the venue, link, ID and passcode in its notes, and "Added by InviteToCal". **Undo** removes it; add it again.
2. Paste a reschedule naming that event (edit sample 07's title and date to match). It appears next to **Moves**; the menu lists other matches and **Search Calendar…**. Return: Calendar shows the new time. **Undo**: the old time is back.
3. Paste a cancellation for it. The first Return says "Press again to delete", the second deletes. **Undo**: it is back.
4. ⌘F: search part of the title, change the end time, **Update Event**. **Delete Event** (twice) works there too. Esc goes back.
5. ⌘E shows all fields and the highlighted message; ⌘E again hides them. Press it quickly several times: no crash. Esc closes.
6. Read a message, change the title, click another app. Open InviteToCal from Spotlight: the same meeting with the changed title. Leave it for over five minutes: an empty paste box. After adding everything: an empty paste box straight away.
7. ⌘Q, then open the app from Spotlight: the paste box opens. Log out and in: nothing appears until you open it from Spotlight.
8. ⋯ > Launch at Login toggles. Check System Settings > General > Login Items. ⋯ > Add New Meetings To changes the calendar.
9. Copy sample 13 and press ⌃⌥Space in another app: the box reads it at once. Press ⌃⌥Space again: the box closes. Again: the meeting comes back (not read twice). Copy sample 01, ⌃⌥Space: sample 01 replaces it.
10. Menu bar: the icon shows today's date. Add a test event starting in 16 minutes; within about a minute and 15 seconds the weekday in the icon turns orange, and the tooltip names the event. When it starts, the icon goes back to normal.
12. Alerts: ⋯ › Meeting Alerts › Show Sample Alerts shows both banners at the top right; typing elsewhere is not interrupted; Join opens the browser; ✕ dismisses. Add a Work event starting in 6 minutes with a Meet link in its location: at 5 minutes "IN 5 MIN" with a sound, gone after 20 s; at the start "STARTING NOW" with Join, staying until joined, dismissed or 10 minutes in. Move it 10 minutes later: it alerts again. Turn ⋯ › Meeting Alerts › On off: nothing shows.
11. Click the icon: the week strip and Today/Tomorrow. ← → change the day, T returns. Click an event: Calendar opens on it (a repeating one too). Join opens the meeting link. ⋯ › Calendars in Menu Bar: unticking Work empties the list.

## Not covered automatically

- EventKit writes, and syncing with Exchange or Google accounts
- Keyboard focus order and VoiceOver
- Opening from Spotlight, the paste trigger, the ⋯ menu, and the login-launch check (verified by hand only)
- The global hotkey, the status item, the icon's timing and the Calendar link (verified by hand only)
- Alerts on the real screen: sound, staying out of the keyboard, full-screen spaces, wake from sleep (the timing logic is covered by the timeline run)
- Messages longer than the model's context window (handled with an error message, but not in the samples)
