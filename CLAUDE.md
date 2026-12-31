# Scan Sorter

A macOS app (Apple Silicon, macOS 13+, SwiftUI) that takes flatbed scans of
several photos at once, finds each photo, straightens it, turns it the right
way up and saves it as a file of its own. **The user is digitising family
photos, not a programmer: explain in those terms** (what they will see, which
photos, which files).

Built to the house style of the user's other repos: **Good Idea**
(github.com/KallumS/Good-Idea) is the reference. When in doubt about the look,
the words or how the docs are kept, do what Good Idea does.

## Shape of it

| | |
| --- | --- |
| `Sources/ScanSorterCore/PhotoDetector.swift` | Finding photos: plain Swift, no Apple frameworks, so it is testable anywhere. Background estimate, colour + edge mask, morphology, components, minimum-area rectangles. |
| `Sources/ScanSorterCore/Geometry.swift` | Points, quads, convex hull, rotating calipers. |
| `Sources/ScanSorterCore/Formats.swift` | `ScanSource` (a file and a page) and `OutputFormat`. |
| `Sources/ScanSorterCore/ImageSupport.swift` | Reading (ImageIO, PDF pages at native resolution), rendering, writing every format; `PhotoExtractor` cuts a photo out with Core Image. |
| `Sources/ScanSorterCore/OrientationDetector.swift` | Vision: faces, then bodies, then text, in each of four turns. |
| `Sources/ScanSorterCore/ScanProcessor.swift` | Analyse a scan; export its photos. `ProcessingOptions`. |
| `Sources/ScanSorterCore/ExportNames.swift` | What exported photos are called, and which files already there they'd write over. |
| `Sources/ScanSorterCore/HousePalette.swift` | The house colours as data, so tests can hold their rules. |
| `Sources/ScanSorter/` | The window. `Theme.swift` (colours, fonts, `Px`, `HouseButtonStyle`, `HouseCheckboxStyle`, `ChoiceRow`, `FlowRow`), `AppModel.swift` (state, the queue, messages with Undo, export), the views. |
| `docs/COLOUR.md` | The colour scheme and where each colour goes. Kept by hand. |
| `docs/decisions/` | Why things are the way they are, one file per decision. |
| `docs/sessions/` | What happened in a session, written at the end of it; the chat itself beside it. |
| `docs/HANDOVER.md` | The prompt to start a fresh session with. Update it at the end of each session. |
| `tools/prototype/` | The detector in Python (numpy), where it was worked out. Try detector changes here first. |
| `scripts/` | `build-app.sh` (the .app bundle), `make-icon.swift` (the icon). |

## Rules for new code

- **Colour**: only `Theme`/`HousePalette` colours. The accent (`#FFF200`) is
  for what is on and nothing else. Every button takes the ink. Words at least
  7:1 on what they sit on; `#D2483F` and `#8A919C` never letter words.
  Greys blue-shifted (R < G < B).
- **Size**: every font through `houseFont`/`houseText`, every fixed size
  through `Px` (Text Size scales it). Controls `Px.control` tall, `Px.gap`
  apart. Rows of buttons in a `FlowRow`.
- **Buttons**: `HouseButtonStyle()` (chosen: `HouseButtonStyle(chosen: true)`,
  which adds the ink bar); tick boxes `HouseCheckboxStyle()`; a row of
  choices `ChoiceRow`.
- **Words** (Apple's writing guidelines, Good Idea's 0030): buttons, toggles
  and menu items in title style, verb first; "…" one character, only where
  more is asked first; labels, hints and tooltips in sentence case with full
  stops; em dashes; curly quotes and apostrophes; messages say what happened,
  then what to do. `HouseStyleTests` checks the code's strings.
- **Messages** go through `model.say(text, warn:, undo:)`, shown at the top
  until dismissed. Anything that loses the user's work carries an Undo.
- **Settings** decode field by field: anything missing or nonsense goes back
  to its default (`init(from:)` in `ProcessingOptions`, `DetectionSettings`,
  `AppSettings`). Add a field there when you add a setting.
- **Formats**: a new output format is a case of `OutputFormat` with its type
  identifier; `ImageSupport.canWrite` decides if it's offered.

## Tests

```
swift test -c release
```

Release, because the detector's loops are slow in debug. `PhotoDetectorTests`
paint synthetic scans; `ScanProcessorTests` and `FormatTests` round-trip real
files in every format; `HouseStyleTests` hold the palette and the writing.
There is no Swift toolchain in a Linux container (and download.swift.org is
blocked): the tests run on GitHub Actions. Push, then read the results from
the check runs:

```
gh api repos/KallumS/Scan-Sorter/commits/<sha>/check-runs --jq '.check_runs[] | [.id,.name,.status,.conclusion] | @tsv'
gh api repos/KallumS/Scan-Sorter/check-runs/<id>/annotations --jq '.[] | "\(.path):\(.start_line) \(.message)"'
```

Actions logs are blocked by the proxy, so the workflow turns every compiler
and test error into an annotation. Two jobs: `macos-15` (arm64) and
`macos-15-intel`. In December 2026 the arm64 job was cancelled every time for
lack of runners; the Intel job reports, and still builds the Apple Silicon app.
Wait for them with a Monitor, not sleeps.

A detector change can be tried first in Python (`tools/prototype/`) on the
same painted scans.

## Releasing

`scripts/build-app.sh` builds `build/Scan Sorter.app`; CI uploads it zipped as
an artifact on every push (`ScanSorter-app-macos-15-intel`, and
`ScanSorter-app-macos-15` when that job runs).

At the end of a session: a session log in `docs/sessions/` (never rewrite an
old one), a decision record for any change in behaviour, and `CLAUDE.md`, the
README and `docs/HANDOVER.md` brought up to date.

## What has been learned

- **Measure contrast before writing a colour down.** Two of the first greys
  chosen for the selected row and the message bar put the dim text under
  7:1; `HouseStyleTests` would have caught it, but only after a CI round.
- **SwiftUI concurrency**: a local function inside `withTaskGroup`'s closure
  is not on the main actor, so it can't touch the model's state; make it a
  method of `AppModel` instead.
- **Wording tests read the source**: a string built with interpolation that
  holds quotes defeats a simple literal regex. Keep message checks
  line-based (`say("` lines end with `."`).
- **CI virtual machines may not encode HEIC or AVIF**; the format tests skip
  those two when writing fails, rather than fail.
- **The app has not yet been seen running.** Everything above is held by
  tests, not by eyes: when the user reports what they see, believe that over
  the tests.
