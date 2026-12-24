# InviteToCal user guide

## The quick way: Spotlight and the paste box

1. In WhatsApp, select the meeting message and copy it (⌘C).
2. Press **⌘Space**, type **InviteToCal** (usually "inv" is enough), press **Return**. (Or choose **Paste a Message…** in the menu bar.)
3. A small box appears. Press **⌘V**. The message is read as soon as it is pasted; if you type instead, press **Return** to read. Reading takes a few seconds and happens on your Mac.
4. Check the fields. The panel starts on the date. **Tab** moves through date, start, end and location; date and time fields take typing or the arrow keys. Click the title to change it.
5. Press **Return**.

What Return does depends on the message:

| Message | Panel shows | Return |
|---|---|---|
| New meeting | Title, date, start and end, venue, link, calendar | Adds the event |
| Several meetings | "1 of 3" in the top right | Adds this one, then **Return** again goes to the next |
| Moves a meeting | The event it found ("Moves") and the new time | Updates that event |
| Cancels a meeting | The event it found ("Deletes") | The first Return asks "Press again to delete"; the second deletes |
| Not a meeting | A short note and the start of the text | Nothing to do; **Paste Another** or **Esc** |

Other keys in the panel:

| Key | Action |
|---|---|
| ⌘E | Open the same message in the main window |
| Esc | Close the panel |

After a change, the footer says what was done, with an **Undo** link.

A line under the fields warns you when the meeting clashes with something already in your calendar, or when the message gave no end time (the meeting is then one hour).

If the found event is not the right one, press ⌘E and pick another in the main window.

## The main window

Open it from the menu bar (**Open InviteToCal**) or with ⌘E in the panel. If you are typing in the main window and open InviteToCal from Spotlight, the window stays. While it is open, InviteToCal also shows in the Dock.

### Left side

**Message.** Paste with ⌘V or the **Paste** button, then **Read Message** (⌘Return). After reading, the message card shows the parts the model used highlighted:

| Colour | Meaning |
|---|---|
| Blue | Title |
| Yellow | Date and time |
| Green | Venue |
| Grey | The earlier time, for a reschedule |

The highlights show where each value came from. If something is highlighted in the wrong place, fix that field. **Edit Message** goes back to editing the text.

**Summary.** Under the message, a short summary: Title, When, Where, and any link, meeting ID, passcode, organiser, people and agenda the message gave. Click **Edit** to change any of them, including the date and times. Empty fields appear too, so you can fill them in. **Done** returns to the summary. Moving the start keeps the meeting's length, as Calendar does. The link, meeting ID, passcode, organiser, people and agenda go into the event's notes.

For several meetings, a row of tabs above the summary switches between them.

**Corrections.** When the app corrected the model's answer, a small "2 corrections" link appears next to the buttons. It lists what changed, for example "Cleared the venue … : it is a time zone label" or "Merged 4 entries into 1 meeting". Open it if a result surprises you.

### Right side: the day

The day of the selected meeting, with your existing events in grey and the meeting as a dashed box. It updates as you change the date or times.

- If the meeting overlaps an event, both are shown side by side, the clashing event gets an orange edge and "clash", and a line under the date names it.
- For a reschedule, the old time is shown faded and the new time dashed. If the old time is on another day, **Show old time** jumps there.
- For a cancellation, the event to delete is shown faded with "Will be deleted".
- The arrows and **Today** move between days.

### Toolbar

- **On-device** (green dot) or **Model unavailable** (orange). Hover for the reason.
- **Calendar** menu, with each calendar's colour: where new meetings go. The choice is remembered.
- **Find Event**: search box. See below.

### Reschedules

When a message moves a meeting, the app looks for the event you already have. It searches from 7 days before to 60 days after the date in the message, and scores each event by:

- how similar its title is,
- whether it is on the date and at the time the message names,
- whether InviteToCal added it.

Under **Event to move** you see the best few, each with its reasons ("similar title, same day, same time, added by InviteToCal"). The best one is picked; click another to change it.

The **Was / New** rows compare the old and new times. Whatever the message leaves out comes from the existing event: the date if only the time moved, the time if only the date moved, and the length if no end time is given. If the message gives no new time at all ("new date will be informed"), click **Set Time** when you know it.

**Update Event** changes the title, times, venue and link of the picked event. Its own notes are kept.

### Cancellations

Same list, under **Event to delete**. **Delete Event…** asks before deleting. Right after, **Undo** next to "Event deleted" puts it back.

### Find Event

Type in the toolbar search box to find any event from 30 days back to 180 days ahead, by title, venue or notes. Click one to edit its title, start, end and venue, then **Update**, or **Delete…** it. If the current message is a reschedule or cancellation and the app picked the wrong event, select the right one and click **Use for Message**. **Done** closes the search.

### Undo

After any add, update or delete, **Undo** appears next to the result. (It has no ⌘Z shortcut on purpose: ⌘Z keeps undoing your typing in the fields.) The menu bar menu also has **Undo: …** for the last change. Undo covers the most recent change only.

## Menu bar menu

| Item | What it does |
|---|---|
| Paste a Message… | Opens the paste box |
| Open InviteToCal | Opens the main window |
| Undo: … | Undoes the last change |
| Launch at Login | On or off |
| Quit InviteToCal | Quits. Opening it from Spotlight starts it again, straight into the paste box |

## Troubleshooting

**"Model unavailable"**: turn on Apple Intelligence in System Settings and wait for the model to download. In Terminal, `fm models` should list `system (AFM 3 Core)`.

**"Could not read the message"**: try again. The on-device model sometimes fails briefly when the Mac is short of memory; the app already retries once. A very long message can be too much for the model; copy only the part with the invite.

**"Calendar access is off"**: System Settings > Privacy & Security > Calendars > turn on InviteToCal. After a rebuild of the app, macOS may ask again.

**Spotlight opens the main window instead of the paste box**: that happens once, on the very first run. After that, Spotlight always shows the paste box.

**Launch at login asks for approval**: System Settings > General > Login Items > allow InviteToCal.

**A meeting was skipped**: the note under the message says why. A new meeting needs a date and a start time written in the message; the app will not guess them.
