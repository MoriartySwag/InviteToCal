# InviteToCal user guide

InviteToCal is a small box for adding meetings, plus a calendar icon in the menu bar. It has no window and no Dock icon.

## Adding a meeting

1. In WhatsApp, select the meeting message and copy it (⌘C).
2. Press **⌃⌥Space** anywhere. The box opens and reads what you copied straight away. Reading takes a few seconds and happens on your Mac.

   Other ways in: **⌘Space**, type **InviteToCal**, **Return**, then **⌘V** in the box; or ⋯ › **Paste a Message**.
4. Check the rows. The box starts on the date. **Tab** moves through date, start, end and location; date and time fields take typing or the arrow keys. Click the title to change it.
5. Press **Return**.

What Return does depends on the message:

| Message | The box shows | Return |
|---|---|---|
| New meeting | Title, date, time, location, link, calendar | Adds the event |
| Several meetings | "1 of 3" next to the title | Adds this one; **Return** again goes to the next |
| Moves a meeting | The event it found ("Moves") and the new time | Updates that event |
| Cancels a meeting | The event it found ("Deletes") | The first Return asks "Press again to delete"; the second deletes |
| Not a meeting | A short note and the start of the text | Back to the paste box |

A line under the rows warns you when the meeting clashes with something already in your calendar, or when the message gave no end time (the meeting is then one hour).

After a change, the footer says what was done, with an **Undo** link.

## What ⌃⌥Space does

| Situation | ⌃⌥Space |
|---|---|
| You copied something new since the last read | Reads it at once, replacing anything unfinished |
| Nothing new copied, and the box is open | Closes the box |
| Nothing new copied, and you left a meeting unfinished less than five minutes ago | Brings it back as you left it |
| Otherwise | The empty paste box |

So pressing it twice after one copy does not read the same message twice.

## Leaving and coming back

The box hides when you click another app or press Esc. Press ⌃⌥Space (without copying anything new) or open InviteToCal from Spotlight within **five minutes** and an unfinished meeting is back exactly as you left it, edits included: something not yet added, updated or deleted, a message still being read, text in the paste box, or a search. After five minutes, or once everything in the message is done, you get an empty paste box. Press **⌘N** for an empty box at any time.

## Keys

| Key | Action |
|---|---|
| ⌃⌥Space | Anywhere: read the clipboard (see above) |
| ⌘V | Paste (in the paste box) |
| Return | Read, add, update, delete, or go to the next meeting |
| Tab | Next field |
| ⌘E | Show or hide all details |
| ⌘[ and ⌘] | Previous and next meeting, when a message has several |
| ⌘N | Paste another message |
| ⌘F | Find an event in your calendar |
| Esc | Close the box (in Find: go back) |
| ⌘Q | Quit |

⌘Z has no undo-event meaning on purpose: it keeps undoing your typing in the fields. Use the **Undo** link.

## All details (⌘E)

Shows the online link, meeting ID, passcode, organiser, people and agenda, all editable. They go into the event's notes. Below them is the message itself, with the parts the model used highlighted:

| Colour | Meaning |
|---|---|
| Blue | Title |
| Yellow | Date and time |
| Green | Venue |
| Grey | The earlier time, for a reschedule |

If something is highlighted in the wrong place, fix that field. A long message scrolls inside the box.

When the app corrected the model's answer, an ⓘ appears next to the title. Hover over it to see what changed, for example "Merged 4 entries into 1 meeting".

## Reschedules and cancellations

The app looks for the event you already have, from 7 days before to 60 days after the date in the message. It scores each event by how similar the title is, whether it is on the date and at the time the message names, and whether InviteToCal added it. The best one is picked.

If it picked the wrong one, click the event next to **Moves** or **Deletes**. The menu lists the other likely events and **Search Calendar…**, which finds any event by name; choosing one takes you back to the meeting.

Whatever a reschedule leaves out comes from the existing event: the date if only the time moved, the time if only the date moved, and the length if no end time is given. If the message gives no new time ("new date will be informed"), click **Set** when you know it. Updating changes the title, times, location and link; the event's own notes are kept.

## Find Event (⌘F)

Type part of a title, place or note to find any event from 30 days back to 180 days ahead. Click one to change its title, start, end or location, then **Update Event**, or **Delete Event** (click twice). Esc goes back.

## The menu bar calendar

The icon shows the weekday above today's date ("TUE / 29"). From **15 minutes before** an event in the calendars it shows until the event starts, the weekday turns **orange**; hover over it to see which event and how soon.

Click it for the calendar:

- **The week** across the top, with a dot for each event (up to three). Click a day to show it. **‹ ›** move a week; **Today** comes back.
- **The list** shows the chosen day and the next one (Today and Tomorrow, unless you picked another day). All-day events are one small line at the top of each day. Past events are faded; the one in progress says **now**; one starting within 15 minutes is tinted orange with "in 12 min". Those two get a **Join** button when the event has a Google Meet, Zoom, Teams or Webex link.
- A long list **scrolls** inside the panel instead of making it taller.
- **Click an event** to open it in Calendar.

Keys in the calendar: **← →** previous and next day, **↑ ↓** previous and next week, **T** today, **⌘F** find, **Esc** close.

**Which calendars:** ⋯ › **Calendars in Menu Bar**. The first time, it shows your iCloud calendar named "Work" (or any calendar with "Work" in its name, or all of them if there is none). The choice also decides when the icon turns orange. It does not affect where new meetings go; that is **Add New Meetings To**.

## Meeting alerts

For meetings in the **Calendars in Menu Bar**, a banner appears at the top right of the screen:

| When | Banner | Goes away |
|---|---|---|
| 5 minutes before every meeting | "IN 5 MIN", title, time, place, with **Join** if it has a video link | After 20 seconds (it waits while the pointer is on it), or when the meeting starts |
| At the start of a meeting with a Google Meet, Zoom, Teams or Webex link | "STARTING NOW" with **Join** and **Open in Calendar** | When you join or dismiss it, or 10 minutes into the meeting |

A soft sound plays with each new banner. Banners stack when meetings overlap. They never take the keyboard while you type; click a banner first, then **Return** joins and **Esc** dismisses. ✕ dismisses with the mouse.

Each alert comes once. If a meeting is moved, it alerts again at its new time; if it is deleted, its banner goes. If the Mac was asleep, the alert appears on waking if the meeting is still within its window.

Banners show even in Focus or Do Not Disturb (the app cannot read the Focus state). Turn them off in ⋯ › **Meeting Alerts** › **On**. **Show Sample Alerts** shows both kinds with a made-up meeting.

## The ⋯ menu

At the top right of the box, and at the bottom right of the menu bar calendar:

| Item | What it does |
|---|---|
| Add Meeting from Clipboard (⌃⌥Space) | Reads the clipboard |
| Paste a Message | Empty paste box |
| Find Event… | Search your calendar |
| Undo: … | Undoes the last change (only when there is one) |
| Add New Meetings To | Which calendar new meetings go into; remembered |
| Calendars in Menu Bar | Which calendars the menu bar calendar shows, and which meetings alert; remembered |
| Meeting Alerts | **On** or off; **Show Sample Alerts** |
| Launch at Login | On or off |
| Quit InviteToCal | Quits; the hotkey and menu bar icon stop. Spotlight starts it again |

Hovering over ⋯ shows a problem with the model or the login item, if there is one. If another app already uses ⌃⌥Space, the menu says so.

## Troubleshooting

**"Model unavailable"**: turn on Apple Intelligence in System Settings and wait for the model to download. In Terminal, `fm models` should list `system (AFM 3 Core)`.

**"Could not read the message"**: try again. The on-device model sometimes fails briefly when the Mac is short of memory; the app already retries once. A very long message can be too much for the model; copy only the part with the invite.

**"Calendar access is off"**: System Settings > Privacy & Security > Calendars > turn on InviteToCal. After a rebuild of the app, macOS may ask again.

**⌃⌥Space does nothing**: another app uses it (check ⋯). Shortcut managers are the usual cause; free the shortcut there, then quit and reopen InviteToCal.

**The box disappeared**: it hides when you click another app. Press ⌃⌥Space or open InviteToCal from Spotlight again. Within five minutes, an unfinished meeting comes back as you left it; after that, or once everything is added, you get an empty paste box. **⌘N** gives an empty box at any time.

**Launch at login asks for approval**: System Settings > General > Login Items > allow InviteToCal.

**A meeting was skipped**: the note says why. A new meeting needs a date and a start time written in the message; the app will not guess them.
