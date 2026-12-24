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
INVITETOCAL_SNAPSHOT=/tmp/out.png INVITETOCAL_SAMPLE=samples/07-reschedule-date.txt .build/debug/InviteToCal
INVITETOCAL_SNAPSHOT=/tmp/panel.png INVITETOCAL_PANEL=1 INVITETOCAL_SAMPLE=samples/13-missing-end-time.txt .build/debug/InviteToCal
INVITETOCAL_SNAPSHOT=/tmp/find.png INVITETOCAL_FIND=privacy INVITETOCAL_SAMPLE=samples/09-cancel.txt .build/debug/InviteToCal
```

`INVITETOCAL_PANEL=paste` shows the empty paste box. Add `INVITETOCAL_APPEARANCE=light` or `=dark` to check both appearances, `INVITETOCAL_EDIT=1` for edit mode, or `INVITETOCAL_EMPTY=1` for the empty window.

These read the sample with the real model against made-up events (in `DebugSnapshot.swift`), render the window to a PNG and quit. They need no calendar access and don't touch the clipboard. A window appears briefly. Use them to check layout: highlights, the day view, clashes, the panel. In snapshot mode, Add is disabled because there is no calendar, and the window is inactive, so blue buttons draw grey.

## 4. Manual checklist (real calendar)

The EventKit calls (add, update, delete, undo, search) are not run automatically, because that would write to your calendars. Use a spare calendar for this list:

1. Paste sample 13 and **Add**. The event appears in Calendar with the venue, link, ID and passcode in its notes, and "Added by InviteToCal".
2. Paste a reschedule naming that event (edit sample 07's title and date to match). The event appears first under **Event to move**, with "added by InviteToCal". **Update Event**: Calendar shows the new time. **Undo**: the old time is back.
3. Paste a cancellation for it. **Delete Event…** asks for confirmation, and the event is gone. **Undo**: it is back.
4. **Find Event**: search part of the title, change the end time, then **Update Event**. **Delete…** works there too.
5. Panel: copy sample 02, ⌘Space, "InviteToCal", Return. The paste box shows; ⌘V reads at once. Focus then starts on the date; Tab moves through the fields; Return adds; **Undo** undoes; ⌘E opens the window with the same meeting; Esc closes.
6. Quit, then open the app from Spotlight: the paste box opens. Log out and in: nothing opens, the icon is in the menu bar.
7. Menu bar: Launch at Login toggles. Check System Settings > General > Login Items.

## Not covered automatically

- EventKit writes, and syncing with Exchange or Google accounts
- Keyboard focus order and VoiceOver
- Opening from Spotlight, the paste trigger, and the login-launch check (verified by hand only)
- Messages longer than the model's context window (handled with an error message, but not in the samples)
