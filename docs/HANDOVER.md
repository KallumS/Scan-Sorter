# Starting a fresh session

Paste the prompt below into a new Claude Code session on this repository
(branch `claude/clever-hamilton-gsfcae`, or `main` once it is merged). It is
kept here so it survives the session that wrote it; update it at the end of
each session.

---

I'm continuing work on **Scan Sorter**, my Mac app (Apple Silicon) for
digitising family photos: I scan several prints at once on a white or black
background, and it finds each photo, straightens it, turns it the right way
up and saves it as a file of its own. I'm not a programmer, so please explain
things in terms of what I'll see: which photos, which files.

Where we are: the app is built (SwiftUI, macOS 13+) and passes its tests on
GitHub's Intel Mac runner. It reads every image format macOS can open plus
PDF (each page of a PDF or multi-page TIFF is a scan), and saves JPEG, HEIC,
PNG, TIFF, JPEG 2000, WebP, AVIF, GIF, BMP or PDF. The window follows the
house style of my **Good Idea** repo (github.com/KallumS/Good-Idea): its
colour scheme and Apple's writing and HIG guidelines.

Before you change anything, please:

1. Read `CLAUDE.md` all the way through: the shape of the code, the rules for
   new code (colour, sizes, buttons, words, messages, settings, formats) and
   how the tests run.
2. Read `docs/decisions/README.md` and the latest session log in
   `docs/sessions/` (the full chat is beside it) to see where we left off and
   what was left open.
3. There is no Swift in the container. Push to the branch and read CI's
   results from the check-run annotations
   (`gh api repos/KallumS/Scan-Sorter/commits/<sha>/check-runs`, then
   `.../check-runs/<id>/annotations`); Actions logs are blocked. The arm64
   job is often cancelled for lack of runners; the Intel one is the one that
   reports.
4. For a change to how photos are found, try it first in
   `tools/prototype/` (Python, numpy) on the painted scans, then port it.

How I like the work done:

- Look and words as Good Idea does them: the house colours only, yellow for
  what is chosen and nothing else, every word 7:1, Text Size scaling
  everything, Apple's capitalisation and punctuation. `HouseStyleTests`
  checks the strings.
- Anything that loses my work gets an Undo.
- A decision record for anything that changes how the app behaves, and a
  session log at the end (never rewrite an old one); update this handover,
  `CLAUDE.md` and the README.
- Commit and push as you go, to the branch.
