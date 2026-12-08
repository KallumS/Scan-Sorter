# 0001. The window follows the house style and Apple's HIG, as Good Idea does

Taken 2026-12-08. Stands.

## Context

The user asked for Scan Sorter's look and words to follow the guidelines in
their Good Idea repository: the house colour scheme (Good Idea's
`docs/COLOUR.md`), Apple's writing guidelines (its decision 0030) and Apple's
HIG Foundations (its decision 0031 and `docs/apple-hig-review.md`). The first
version used the system's look: a blue accent, system toolbar and sidebar,
alerts for messages.

Good Idea is a ReaImGui script; Scan Sorter is a native SwiftUI app. The rules
are taken over as they are; how each is met differs, and this says how.

## Decision

**Colour** (`docs/COLOUR.md`, `HousePalette.swift`, `Theme.swift`):

- Always dark, on the house ground `#23272E`; the scan sits on the roll's
  `#111419`; the list is sunken `#1A1D23`; the top bar `#1B1F25`.
- Every button is the controls' grey lettered in the ink `#14171C`, chosen or
  not (`HouseButtonStyle`). No system blue anywhere: the window's tint is the
  controls' grey.
- **The accent is for what is on, and only that**: a chosen button, a ticked
  box, the selected scan (a bar down its left edge) and the selected photo
  (outline, corner marks, number). Not for the Export button, not for progress.
- Warnings mark in `#D2483F` (a photo's outline, a triangle) and letter in
  `#FF9E96`.

**Writing** (Good Idea's 0030):

- Buttons, toggles, menu items and window titles in title style, a verb first
  where they act: Add Scans…, Detect All Again, Export All Photos, Remove from
  List, Turn Photos the Right Way Up.
- "…" (one character) on anything that asks for more first: Add Scans…,
  Choose Folder….
- Row labels, hints, tooltips and the status line in sentence case; whole
  sentences end with a full stop; an em dash between phrases; curly quotes and
  apostrophes.
- Messages say what happened, then what to do: "Couldn’t read “x.jpg”. Check
  that it’s an image or PDF, then add it again."

**Foundations** (Good Idea's 0031):

- **Contrast**: every word at least 7:1 on whatever it sits on.
- **Text Size** in the View menu, 100% to 200%, ⌘= ⌘- ⌘0, saved. The system
  font at 13 points; every font and fixed size goes through it (`houseFont`,
  `Px`).
- **Controls 28 points tall, 12 apart** (`Px.control`, `Px.gap`).
- **Not colour alone**: a chosen button has an ink bar under its label, the
  selected scan a bar, the selected photo corner marks; a photo to check has a
  triangle as well as a red outline.
- **Nothing important at the bottom**: actions and progress in a bar at the
  top; **the message** under it, until Dismiss or a newer one.
- **Undo** in the message for anything that loses work (removing scans or a
  photo, detecting again over your changes, Restore Defaults), also ⌘Z.
- **Esc** lets go of the selected photo, then the message.
- **Rows wrap** (`FlowRow`) so nothing runs off at 200%.

## Consequences

- A native app gets what a ReaImGui script could not: VoiceOver reads every
  control (photos carry labels saying their number, turn and anything to
  check), Full Keyboard Access reaches every button, and the window follows
  Increase Contrast and Reduce Motion where the system draws.
- Not met: the focus ring is the system's (the house's `#F2F4F7` ring can't be
  set on a SwiftUI button on macOS 13); the scrollbars are the system's.
- `HouseStyleTests` hold the palette (blue greys, 7:1 words, ink on every
  button) and the writing (one-character ellipsis, curly quotes, em dashes,
  title-style buttons, messages ending in a full stop). A new string has to
  pass them.
