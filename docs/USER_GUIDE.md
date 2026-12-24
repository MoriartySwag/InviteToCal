# InviteToCal user guide

## The quick way: the panel

1. In WhatsApp, select the meeting message and copy it (⌘C).
2. Press **⌃⌥Space** anywhere. (Or open InviteToCal from Spotlight, or choose **Add from Clipboard** in the menu bar.)
3. The panel reads the clipboard straight away. Reading takes a few seconds and happens on your Mac.
4. Check the fields. **Tab** moves through them; the date and time fields take typing or the arrow keys.
5. Press **Return**.

What Return does depends on the message:

| Message | Panel shows | Return |
|---|---|---|
| New meeting | Title, date, start and end, venue, link, calendar | Adds the event |
| Several meetings | "1 of 3" in the top right | Adds this one, then **Return** again goes to the next |
| Moves a meeting | The event it found ("Moves") and the new time | Updates that event |
| Cancels a meeting | The event it found ("Deletes") | Asks for confirmation, then deletes |
| Not a meeting | A short note and the start of the text | Nothing to do; **Esc** closes |

Other keys in the panel:

| Key | Action |
|---|---|
| ⌘E | Open the same message in the main window |
| Esc | Close the panel |

After a change, an **Undo** button appears at the bottom of the panel.

A line under the fields warns you when the meeting clashes with something already in your calendar, or when the message gave no end time (the meeting is then one hour).

If the found event is not the right one, press ⌘E and pick another in the main window.

## The main window

Open it from the menu bar (**Open InviteToCal**) or with ⌘E in the panel. While it is open, InviteToCal also shows in the Dock.

### Left side

**Message.** Paste with ⌘V or the **Paste** button, then **Read Message** (⌘Return). After reading, the message is shown with the parts the model used highlighted:

| Colour | Meaning |
|---|---|
| Blue | Title |
| Orange | Date and time |
| Green | Venue |
| Grey | The earlier time, for a reschedule |

The highlights show where each value came from. If something is highlighted in the wrong place, fix that field. **Edit Message** goes back to editing the text.

**Fields.** Every field can be changed before anything is saved: title, date, start, end, venue, online link, meeting ID, passcode, organiser, participants, agenda and notes. Moving the start keeps the meeting's length, as Calendar does. The link, meeting ID, passcode, organiser, participants and agenda go into the event's notes.

For several meetings, a **Meeting** menu above the fields switches between them.

**What the checks changed.** At the bottom, a collapsed list says what the app corrected after the model answered. For example: "Cleared the venue … : it is a time zone label", or "Merged 4 entries into 1 meeting". Open it if a result surprises you.

### Right side: the day

The day of the selected meeting, with your existing events in grey and the meeting as a dashed box. It updates as you change the date or times.

- If the meeting overlaps an event, both are shown side by side, the box turns orange, and a line at the top names the clash.
- For a reschedule, the old time is shown faded and the new time dashed. If the old time is on another day, **Go to Old Time** jumps there.
- For a cancellation, the event to delete is shown faded with "To be deleted".
- The arrows and **Today** move between days.

### Toolbar

- **On-device model ready** (green dot) or **Model unavailable** (orange). Hover for the reason.
- **Calendar** menu, with each calendar's colour: where new meetings go. The choice is remembered.
- **Find Event**: search box. See below.

### Reschedules

When a message moves a meeting, the app looks for the event you already have. It searches from 7 days before to 60 days after the date in the message, and scores each event by:

- how similar its title is,
- whether it is on the date and at the time the message names,
- whether InviteToCal added it.

Under **Event to move** you see the best few, each with its reasons ("similar title, same day, same time, added by InviteToCal"). The best one is picked; click another to change it.

The **Now / New** lines compare the old and new times. Whatever the message leaves out comes from the existing event: the date if only the time moved, the time if only the date moved, and the length if no end time is given. If the message gives no new time at all ("new date will be informed"), click **Set a New Time** when you know it.

**Update Event** changes the title, times, venue and link of the picked event. Its own notes are kept.

### Cancellations

Same list, under **Event to delete**. **Delete Event…** asks before deleting. Right after, **Undo** in the status bar puts it back.

### Find Event

Type in the toolbar search box to find any event from 30 days back to 180 days ahead, by title, venue or notes. Click one to edit its title, start, end and venue, then **Update Event**, or **Delete…** it. If the current message is a reschedule or cancellation and the app picked the wrong event, select the right one and click **Use for This Message**. **Done** closes the search.

### Undo

After any add, update or delete, **Undo** appears at the right of the status bar. (It has no ⌘Z shortcut on purpose: ⌘Z keeps undoing your typing in the fields.) The menu bar menu also has **Undo: …** for the last change. Undo covers the most recent change only.

## Menu bar menu

| Item | What it does |
|---|---|
| Add from Clipboard (⌃⌥Space) | Opens the panel |
| Open InviteToCal | Opens the main window |
| Undo: … | Undoes the last change |
| Launch at Login | On or off |
| Quit InviteToCal | Quits; the hotkey stops working until you open it again |

## Troubleshooting

**"Model unavailable"**: turn on Apple Intelligence in System Settings and wait for the model to download. In Terminal, `fm models` should list `system (AFM 3 Core)`.

**"Could not read the message"**: try again. The on-device model sometimes fails briefly when the Mac is short of memory; the app already retries once. A very long message can be too much for the model; copy only the part with the invite.

**"Calendar access is off"**: System Settings > Privacy & Security > Calendars > turn on InviteToCal. After a rebuild of the app, macOS may ask again.

**The hotkey does nothing**: if another app already uses ⌃⌥Space, the menu bar menu says so. Free the shortcut in that app (or in System Settings > Keyboard > Keyboard Shortcuts > Input Sources), then quit and reopen InviteToCal.

**Launch at login asks for approval**: System Settings > General > Login Items > allow InviteToCal.

**A meeting was skipped**: open **What the checks changed**. A new meeting needs a date and a start time written in the message; the app will not guess them.
