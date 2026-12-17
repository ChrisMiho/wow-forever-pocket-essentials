# CurseForge page drafts (2026-12-17)

Working drafts for the rebuilt CurseForge page. Nothing here is uploaded, and the
live kit one folder up is unchanged. Spec: `docs/superpowers/specs/2026-12-16-curseforge-page-kit.md`.

- `gold2/`: the "Artifact Gold" look. `banner.html` and `banner.png` (1280 by 640, no outer
  border), `avatar.html` (the earlier coin logo, to be replaced by the new mark),
  `feature.html` (the first sample picture), `notes.md` (colours, fonts, smallest text sizes).
- `set/`: the six store pictures, first pass (1280 by 720). `gen.py` writes the six HTML
  pages. The drawing inside each frame is a stand-in for a real screenshot.
- `button/`: the new PE mark (fine ring, compass needles, soft glass) in Gold, Horde and
  Alliance, with its pressed look, and as the store logo. `gen5.py` writes `button5.html`.

To make a PNG from a page, open it in Chrome at the size above, or run Chrome headless with
`--screenshot` and a `--user-data-dir` it can write to.
