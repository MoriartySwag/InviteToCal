# InviteToCal user guide

InviteToCal is one small box. It has no window, no Dock icon and no menu bar icon. You open it from Spotlight.

## Adding a meeting

1. In WhatsApp, select the meeting message and copy it (⌘C).
2. Press **⌘Space**, type **InviteToCal** (usually "inv" is enough), press **Return**.
3. The box says "Paste a meeting message". Press **⌘V**. The message is read as soon as it is pasted; if you type instead, press **Return** to read. Reading takes a few seconds and happens on your Mac.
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

## Leaving and coming back

The box hides when you click another app or press Esc. Open InviteToCal from Spotlight again within **five minutes** and an unfinished meeting is back exactly as you left it, edits included: something not yet added, updated or deleted, a message still being read, text in the paste box, or a search. After five minutes, or once everything in the message is done, you get an empty paste box. Press **⌘N** for an empty box at any time.

## Keys

| Key | Action |
|---|---|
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

## The ⋯ menu

At the top right of the box:

| Item | What it does |
|---|---|
| Paste Another Message | Empty paste box |
| Find Event… | Search your calendar |
| Undo: … | Undoes the last change (only when there is one) |
| Add New Meetings To | Which calendar new meetings go into; remembered |
| Launch at Login | On or off |
| Quit InviteToCal | Quits. Spotlight starts it again, straight into the paste box |

Hovering over ⋯ shows a problem with the model or the login item, if there is one.

## Troubleshooting

**"Model unavailable"**: turn on Apple Intelligence in System Settings and wait for the model to download. In Terminal, `fm models` should list `system (AFM 3 Core)`.

**"Could not read the message"**: try again. The on-device model sometimes fails briefly when the Mac is short of memory; the app already retries once. A very long message can be too much for the model; copy only the part with the invite.

**"Calendar access is off"**: System Settings > Privacy & Security > Calendars > turn on InviteToCal. After a rebuild of the app, macOS may ask again.

**The box disappeared**: it hides when you click another app. Open InviteToCal from Spotlight again. Within five minutes, an unfinished meeting comes back as you left it; after that, or once everything is added, you get an empty paste box. **⌘N** gives an empty box at any time.

**Launch at login asks for approval**: System Settings > General > Login Items > allow InviteToCal.

**A meeting was skipped**: the note says why. A new meeting needs a date and a start time written in the message; the app will not guess them.
