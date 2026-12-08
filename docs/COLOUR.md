# The colour scheme

Every colour the window uses. It is the house scheme, the same as Good Idea,
Starting Blocks, Midi Suggester, Midi Variator, Midi Catalogue and ScaleView:
a dark cool-grey ground, a light grey for the controls raised off it, and one
yellow for whatever is switched on.

Copied from Good Idea's `docs/COLOUR.md` and kept by hand. The values live in
code in `Sources/ScanSorterCore/HousePalette.swift` (outside the window code,
so `HouseStyleTests` can hold the rules below); `Sources/ScanSorter/Theme.swift`
turns them into SwiftUI colours. Change a colour in both places and here.

## The four that carry it

| | value | what it is |
| --- | --- | --- |
| Accent | `#FFF200` | whatever is switched on |
| Controls | `#A9AFBA` | buttons, raised off the ground |
| Ground | `#23272E` | the window behind everything |
| Ink | `#14171C` | the text on any button |

The accent goes on one thing only: the state that is on. In Scan Sorter that
is a chosen button (Background, Format, Text Size), a ticked box, the selected
scan in the list (a bar down its left edge) and the selected photo (its outline,
corner marks and number). Nothing decorative takes it, and nothing else does:
the progress bars and sliders take the controls' grey.

## Where each grey goes

| | | used for |
| --- | --- | --- |
| `#111419` | canvas | behind the scan (Good Idea's piano-roll ground) |
| `#14171C` | ink | the text on every button and badge |
| `#1A1D23` | sunken | the scan list, an unticked box |
| `#1B1F25` | bar | the top bar and the message under it |
| `#1E2228` | row hover | a scan row under the pointer |
| `#22262D` | frame hover | the selected scan row |
| `#23272E` | ground | the window, the photo strip, Settings |
| `#2A2F37` | raised | placeholder thumbnails |
| `#3A404A` | rule | separators, a disabled button |
| `#6D7581` | scroll thumb | (the system draws the scrollbars) |
| `#8A919C` | edge | a tick box's edge, a photo not being saved; never words but disabled ones |
| `#8F96A2` | control held | a button pressed |
| `#A9AFBA` | control | buttons, outlines of photos, their number badges |
| `#B0B6C0` | text dim | hints, labels, the status line (7.4:1) |
| `#BFC5CE` | text number | section headings in Settings (8.6:1) |
| `#C0C6CF` | control hover | a button under the pointer |
| `#DDE1E7` | text | body text (11.4:1) |
| `#F2F4F7` | focus | the box being drawn round a missed photo, the drop outline |

## Off the ramp

`#D2483F`, red, **marks; it does not letter**: the outline of a photo worth
checking, the triangle beside a count to check. At 3.4:1 it is too faint for
words, so a warning's words are `#FF9E96` (7.6:1). Not a shade of the accent,
so a warning can never read as a selection.

## Hover and held

| | rest | hover | held |
| --- | --- | --- | --- |
| Controls | `#A9AFBA` | `#C0C6CF` | `#8F96A2` |
| Accent | `#FFF200` | `#FFF42E` | `#D1C600` |

## Two rules worth carrying

**Keep the greys blue.** R < G < B holds for every grey. A neutral grey at the
same lightness looks right in a diff and flat on screen beside the yellow.
`testEveryGreyIsBlueShifted` holds it.

**Light controls force dark text.** Both button fills are far lighter than the
ground, so every button takes the ink, chosen or not.
`testInkReadsOnEveryButton` holds it.

## Contrast, after Apple's guidelines

Apple asks for 7:1 between small text and its ground in a dark window. On
`#23272E`: body text 11.4:1, secondary 7.4:1, headings 8.6:1, warnings 7.6:1;
the ink 8.2:1 on a grey button and 15.4:1 on the yellow.
`testWordsAreSevenToOneOnTheGround` holds them, and the same words on every
other ground they sit on: the bars, the list and its rows, the canvas. The
ink on a pressed grey button is 6.0:1, held only while the mouse is down.
