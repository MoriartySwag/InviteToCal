# Changelog

## 3.3 (2026-12-29)

- New menu bar icon: the weekday above the date ("TUE / 29"), no frame. Before a meeting, the weekday turns orange.

## 3.2 (2026-12-29)

- Meeting alerts, in the app's own style: a banner 5 minutes before every meeting in the menu bar calendars, and at the start of a meeting with a Meet, Zoom, Teams or Webex link, with Join. Soft sound; banners stack; they never take the keyboard.
- ⋯ › Meeting Alerts: On/off and Show Sample Alerts.

## 3.1 (2026-12-25)

- Fixed: clicking the menu bar icon showed nothing. The calendar panel now opens without activating the app and closes on Esc or a click elsewhere.
- Fixed: "today at 12:34 PM" could give "No meeting found" when the model left the date empty. A new meeting now takes the only date the message names. New sample 17.
- Fixed: a short message could make the model repeat itself until it ran out of room, taking minutes and then failing. Answers are capped, and such a message is retried with seeded sampling.
- An agenda that is mostly not in the message (the model echoing its instructions) is cleared instead of going into the event's notes.

## 3.0 (2026-12-25)

- ⌃⌥Space is back as the main way in. It reads the clipboard at once if you copied something since the last read; otherwise it closes the box, brings back an unfinished meeting from the last five minutes, or shows the paste box.
- Menu bar icon: a calendar page with today's date. It turns orange from 15 minutes before an event until it starts.
- Clicking it opens a week strip with today's and tomorrow's events (or any day you pick): all-day events as one line, past events faded, "now" and "in 12 min", Join for video links, scrolling when long. Clicking an event opens it in Calendar.
- ⋯ › Calendars in Menu Bar chooses what it shows; the first time, the iCloud "Work" calendar.
- The ⋯ menu is shared by both panels and has Add Meeting from Clipboard. Spotlight still opens the paste box.

## 2.5 (2026-12-24)

- Titles are checked against the message. If most of a title's words are not in the message (the model copied the example from its instructions), the subject line or first sentence of the message is used instead, cut before its verb.
- Sample messages, test data and docs no longer name real organisations, offices, projects or vendors; they use made-up equivalents ("Central Tower", "Contoso", "document wallet").

## 2.4 (2026-12-24)

- Fixed: ⌘E (all details) could crash the app and make the box vanish. SwiftUI no longer resizes the window from inside its own layout; the panel resizes itself afterwards.
- Leaving an unfinished meeting and opening InviteToCal again within five minutes brings it back as it was. After five minutes, or once everything is done, it opens an empty paste box.

## 2.3 (2026-12-24)

- The paste box is now the whole app. Removed the main window (with its day view) and the menu bar item; the app has no window, Dock icon or menu bar icon.
- Moved into the box: ⌘E shows all fields and the highlighted message; ⌘F finds, edits and deletes any event; the Moves/Deletes row picks another event or searches the calendar; ⌘[ and ⌘] step through several meetings.
- New ⋯ menu in the box: Paste Another Message (⌘N), Find Event (⌘F), Undo, Add New Meetings To, Launch at Login, Quit (⌘Q).
- Fixed a crash when ⌘E showed a long message: the panel grew taller than the screen and AppKit and SwiftUI kept resizing it. Details now scroll.

## 2.2 (2026-12-24)

- Removed the ⌃⌥Space global hotkey.
- Opening InviteToCal from Spotlight (⌘Space, "InviteToCal", Return) shows a paste box; ⌘V reads the message straight away. Works whether or not the app is already running. Launches at login stay silent.
- Menu bar: **Add from Clipboard** is now **Paste a Message…**.
- After a message with no meeting, **Paste Another** returns to the paste box.

## 2.1 (2026-12-24)

- Redesigned the main window to match the agreed mockup C:
  - the message in a card with highlights;
  - a short Title / When / Where summary, with **Edit** for all fields;
  - **Add to Calendar** as the main button;
  - a quieter day sidebar where clashes are marked on the clashing event.
- Fixed: the Read Message and Clear buttons were hidden under the status bar. The split views that ignored the bottom inset are gone.
- Redesigned the panel to match mockup D:
  - borderless, with the title as a header and label/value rows;
  - a footer of key hints (⇥ next field, ⌘E edit, ↩ add);
  - focus starts on the date;
  - cancellations take a second Return instead of a dialog.
- Light and dark mode both checked; all colours adapt.
- New app icon (`scripts/make-icon.swift`).

## 2.0 (2026-12-24)

### Reader

- Each message is classified as a new meeting, reschedule, cancellation or not a meeting. Clear wording ("stands cancelled", "postponed to") overrides the model.
- New fields: end time, old date and time (reschedules), meeting ID, passcode, organiser, participants and agenda, alongside title, date, start, venue and link.
- The model copies text as written. Dates and times are converted in Swift (`DateResolver`, new `TimeParser`).
- Code checks:
  - the date and start time must be written in the message;
  - venue, link, ID, passcode and names must appear in it;
  - meetings at the same time, or listed under an agenda, are merged;
  - weak titles ("Meeting on 12/01/2027") fall back to the Subject/Topic line or first meaningful line;
  - a missing end time means one hour.
- "Today" and "tomorrow" count from the WhatsApp timestamp when there is one.
- A failed model call is retried once.
- Fixed: cancellations and postponements became new meetings; casual chat produced meetings with invented times; an invite with an agenda list became one meeting per item; weak titles.

### Calendar

- Events the app creates are tagged "Added by InviteToCal" in their notes.
- Reschedules and cancellations find the existing event: similar title, near the date in the message (7 days before to 60 days after), with tagged events preferred.
- Update and delete, both with Undo. Delete asks for confirmation.
- Clash detection.

### Main window

- The message is shown with the title, date and time, venue and earlier slot highlighted where the model found them.
- Every field is editable, with native date and time pickers.
- Day view with existing events in grey and the meeting dashed. It updates live, shows overlaps side by side, labels clashes, and shows the old slot faded for reschedules.
- Toolbar with model status, a calendar menu with colours, and Find Event to edit or delete any event.

### Menu bar and panel

- Menu bar app. The Dock icon shows only while the main window is open.
- ⌃⌥Space opens a floating panel that reads the clipboard at once. Tab moves through fields, Return adds or updates, ⌘E opens the main window, Esc closes.
- Opening the app from Spotlight also opens the panel.
- Launch at login, on by default, with a toggle in the menu.

### Development

- New `InviteCore` library shared by the app and two tools: `reader-eval` (16 samples with expected results) and `core-check` (65 logic checks).
- Debug-only UI snapshot mode.
- Docs: user guide, architecture and testing.

## 1.0

- Paste a WhatsApp meeting message. The on-device model reads the title, date, times, venue, link and notes. Review and add to Calendar.
