# CurseForge page kit, rebuilt (2026-12-16)

Status: waiting for the owner's approval. Nothing is uploaded by this work.

## Why

Pocket Essentials is now playable every day on a handheld. The owner wants to publish it on
CurseForge with a page that feels premium and concise, and that sells it as the one addon a
handheld player needs. The page kit in `curseforge/` dates from 2026-11-20: it sells nine
features, its pictures are all drawings, and its wording no longer matches the addon.

## Goals

- A new look, wording and picture set for every field of the CurseForge project form.
- Text that stays readable when CurseForge shows a picture at about half size.
- Wording that matches 0.29.0 (Quick Menu, nine tabs, what is and is not Experimental).
- A form guide the owner can follow field by field.

## Not in this work

- No upload to CurseForge and no push.
- No change to the addon, its tests or its build, apart from a check that the release zip
  holds no macOS junk files.
- The README and the Reddit text keep their wording; they get the new banner only if the owner asks.

## Would make it a failure

- A claim on the page that the addon does not keep (a feature, a default, "works everywhere").
- Game art, a game logo, another addon's name (QuestieDB is the one exception), or a drawing
  that could pass for a screenshot.
- Small grey text, a wall of text, or a list of every setting.

## Decided with the owner

- Look: "Artifact Gold". Obsidian black (`#09090b`), one gold (`#f6e7b4` to `#e6cc80` to `#b8893a`)
  with a metallic gradient on display type, ivory text (`#f7efd9`, `#ddd6c5`). Display type Optima
  in capitals, text Avenir Next. The logo is the in-game gold ring with "PE", struck as a coin.
  Quest colours appear only inside a drawn device screen.
- Tagline: "Everything handheld play needs, in your pocket."
- Line under it: "No tiny buttons. No typed commands. No pile of addons. Just one. Built for
  pocket-sized play."
- English game clients only at launch; the page says so.
- The drafts are in `curseforge/drafts/` (banner, six pictures, the new mark).
- 2026-12-17: the banner has no outer border. A picture's frame is one faint line with rounded
  corners and a soft glow, with no corner brackets and no double outline.
- 2026-12-17: the pictures use real screenshots in the frames (approach 1); the overview stays a drawing.
- 2026-12-17: a new mark replaces the coin, for the logo and for the in-game PE button: a fine
  ring with four compass needles, softly lit glass inside, "PE" in the display type. It comes in
  Gold, Horde and Alliance. The in-game button is a later round with its own spec.

## Approaches considered

1. Real screenshots in gold frames. Most trustworthy; needs about eight screenshots from the device.
2. Drawings only. No work for the owner; reads less premium and CurseForge reviewers prefer real pictures.
3. Drawn banner and overview now, framed slots the owner fills with screenshots later (my call
   until the owner picks: it lets the kit be finished today and loses nothing if screenshots arrive).

## What gets built (all in `curseforge/`)

- `avatar.png` 400 by 400 and `banner.png` 1280 by 640, from `source/avatar.html` and `source/banner.html`.
- Six pictures at 1280 by 720 in `images/`: overview (the tabs at a glance), Quests, Bags and
  Vendors, Quick Menu, Screen layout and Combat, Setup and Settings. Each has a headline of at
  most six words, two or three caption points, and a 768 by 432 frame at left 452, top 144.
  A frame holds either a real screenshot or a drawing marked "Illustration, not a screenshot".
- One shared stylesheet for the look, so every picture uses the same colours, type and sizes.
  Smallest sizes at full scale: captions and supporting lines 24 px, labels 16 px, footnote 13 px.
- `summary.txt`: one sentence that leads with what the addon does and names neither the
  audience nor the author (a CurseForge rule), at most 120 characters.
- `description.md`: banner, the tagline and line, a short "what you get" list by tab, one short
  section per picture, then: every feature has its own switch and starts off; the setup guide;
  Screen layout needs the game's Gamepad UI; English clients; QuestieDB as the one dependency
  with credit; links at the bottom.
- `changelog-first-upload.md`: a short player-facing changelog for the first file.
- `FIELDS.md` rewritten for today's form: flavor Forever, categories, the picture carousel and
  its order, Markdown editor, the screenshot list with titles, release type, the QuestieDB relation.
- `source/render.sh` keeps working from the repo (Chrome needs a profile folder it can write to).

## Left to the builder

- The exact wording of each section and caption, in plain words, within the rules above.
- The drawings inside the frames.
- Whether Bags and Vendors, or Screen layout and Combat, read better as one picture or two.

## Checks before it is called done

- Every picture rendered and looked at, at full size and at 55 percent.
- A reviewer reads every claim against the addon at the 0.29.0 build and against CurseForge's
  moderation rules, and greps the kit for other addons' names.
- `scripts/check.sh` and `scripts/test.sh` pass.

## Open for the owner

- The version number of the first upload, and whether to wait for device test 43 of 0.29.0.
