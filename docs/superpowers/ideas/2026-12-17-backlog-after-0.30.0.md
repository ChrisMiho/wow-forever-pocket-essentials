# Ideas backlog (after 0.30.0)

Everything below was wanted or considered for the 0.30.0 round and is not built. Each line says why.
The features are described by what they do, not where the idea came from.

## The game already does it (check on the device before building anything)

- Map coordinates on the world map.
- The vendor price on item tooltips (look at one tooltip on the device first).
- Deleting an item without typing the word DELETE.
- Controller auto loot.

## Not safe, or no data to build it from

- **Auto-pick the only gossip option:** a gossip choice can spend money, start a fight or move the
  player; "only one option" does not make it harmless, and it would be a choice made for the player
  (automation rule 3).
- **Remember the map zoom:** nothing readable to restore it from.
- **Mute chosen sounds:** no list of what the player would want muted, and muting by sound ID is a guess.
- **A search box in our settings:** see "A one-screen settings index" below; the tabs are still few enough.

## Deferred (needs a probe or a device look first)

- Show unexplored areas on the world map.
- Filter duel and drunk spam in chat.
- Hide the talking head.
- Zoom the camera further.
- Boats, zeppelins and zone crossings on the map.
- Flight points and level ranges on the map (the probe should list what the game can tell first).

## Not picked this round

- Hide zone text; hide boss banners; hide event toasts.
- A "skip this cutscene?" offer.
- Dungeon entrances on the map.
- A ring on the map arrow.
- **A sell cap for Sell junk** (stop after N items or N gold): researched, not picked.
- **A gold reserve for Auto repair** (do not repair below N gold): researched, not picked.
- **A one-screen settings index** (every switch in one list).

## Follow-ups that depend on what the device shows

- **Closing the game's leftover boxes safely after an automated accept.** The addon never closes the
  game's own boxes (automation rule 9), so a box may stay up after an accept. If TESTING 44 shows boxes
  left behind, this is the first item of the next round; the log's 2 s and 65 s lines record it.
- **Keeping more than 100 chat lines over a reload.** Needs the game's line limit (128) raised, which we
  do not do. Only after the device shows the restore is clean (typing still works afterwards).
- **Engine-only graphics settings** the owner typed in chat (clutter distance, weather): once the exact
  names are known from the probe's graphics list.
- **The free slots number independent of Bag sorting:** today it shows only while Bag sorting is on.
