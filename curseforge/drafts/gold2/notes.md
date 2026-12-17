# Direction: Artifact Gold (round 2)

**Rationale.** Keeps the addon's in-game identity, the gold ring with "PE", and strikes it as a coin on near-black obsidian. Round 2 keeps the single metal but gives it life: a stronger metallic gradient with a bright horizon line in the name, a warm light bloom behind the artwork, a faint vignette, and a handheld drawing with a filled body, a gold rim light and a small scene on its screen. Colour appears only inside that screen, like gems set in gold.

## Palette
| Hex | Role |
|---|---|
| #09090b | Obsidian, page background |
| #1d1811 | Warm black, broad glow behind the artwork |
| #ecba60 | Bloom gold, only as a soft transparent light behind the handheld, coin and screenshot frame |
| #fff9e0 | Specular highlight, top of the metallic gradient, bevel light |
| #f6e7b4 | Highlight gold |
| #f0d993 | Bright gold, kickers, markers, brand label |
| #e6cc80 | Artifact gold, the main brand colour, lines and frames |
| #c79a45 | Horizon gold, the darkest stop allowed inside display type |
| #b8893a | Rich gold, frame edges |
| #8a6524 | Deep gold, shadow side of the coin band |
| #f7efd9 | Ivory, tagline |
| #ddd6c5 / #e6dfce | Parchment, supporting line and caption points (never darker than #d6cfbe) |
| #8f8878 | Ash, the illustration footnote only |

Metallic gradient (display type, top to bottom, per line): #fff9e0, #f0d68c, #c79a45, #e2c476, #f8eab8.

### Jewel accents (one allowed use)
| Hex | Name |
|---|---|
| #ffd24a | Quest gold |
| #6fd0ff | Quest blue |
| #7be08a | Quest green |
| #ff8f6b | Quest coral |

Allowed only inside the handheld's screen in the illustration: the quest icons on the minimap, the one quest mark in the world, and the fills of the two slim health bars (green and coral). Never in type, frames, backgrounds or the coin.

## Fonts (macOS system, no web fonts)
- Display: Optima (capitals with wide letter-spacing for the name; bold for the "PE" in the mark). Fallbacks: Candara, Gill Sans.
- Body and labels: Avenir Next, medium or demi-bold on black. Fallbacks: Helvetica Neue, Helvetica, Arial.

## Type-size minimums (full size; the store shows images at about 55 to 60 percent)
| Text | Minimum | Used |
|---|---|---|
| Name on the banner | n/a | 76px |
| Headline on a feature picture | 52px | 52px |
| Tagline | n/a | 34px |
| Supporting and body lines | 24px | 24px |
| Caption points on a feature picture | 24px | 24px |
| Small labels and kickers | 16px, letter-spacing at most 0.3em | 16px at 0.26em (banner), 18px at 0.26em (feature kicker), 16px at 0.24em (brand label) |
| Footnote | 13px | 13px |

Body text is never darker than #d6cfbe. No thin grey text on black except the footnote.

## Artboards
- avatar.html: 400 x 400. Coin radius 158, so 42px clear on every side.
- banner.html: 1280 x 640. Handheld drawing 552 x 256 at left 664, top 192.
- feature.html: 1280 x 720. **Screenshot slot: 768 x 432 (exactly 16:9), left 452, top 144** (right edge 1220, bottom edge 576). The frame is drawn outside the slot, so a 768 x 432 screenshot dropped at that spot covers nothing.

## Tagline
Everything handheld play needs, in your pocket.

## Line under it
No tiny buttons. No typed commands. No pile of addons. Just one. Built for pocket-sized play.
