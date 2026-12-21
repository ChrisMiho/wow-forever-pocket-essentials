# Battle.net whispers in the Quick Menu

Status: approved by the owner 2026-12-21 ("lets build it"), built in 0.30.3. Owner agreed the list design (only people who whispered you) and asked for the names to survive a reload. Asked for by the owner after 0.30.3
("We definitely need a Blizzard whisper message or some sort of way to see the Blizzard whispers
in the whisper section"). Would go in the same download as 0.30.3 (one download per round).

## In plain words

When a Battle.net friend whispers you, their name shows up in the Quick Menu's whisper list,
just like a character who whispers you, with the same "waiting for an answer" mark and badge.
Tap the name, press A, and your message goes to that friend. Replying from the Quick Menu (or
with the game's own Reply) clears the mark.

## What is there now

- The Whispers piece listens to `CHAT_MSG_WHISPER` and `CHAT_MSG_WHISPER_INFORM` only
  (`Chat.lua` OnWhisper, :2071-2075). Battle.net whispers never reach the list.
- `OpenChatTo` (`Chat.lua`) can address SAY, PARTY, GUILD, YELL, CHANNEL and WHISPER;
  `CanAddress` knows no `BN_WHISPER`.
- Names are drawn through `Escape` (`|` becomes `||`), which would show a Battle.net name as
  raw text.

## How the game does it (forever branch)

- Events `CHAT_MSG_BN_WHISPER` and `CHAT_MSG_BN_WHISPER_INFORM` (`ChatInfoDocumentation.lua:1086-1111`):
  the same payload as a character whisper. Arg 2 `playerName` is the friend's name as a
  protected Battle.net token (a `|K...|k` string the game draws as the real name); arg 13
  `bnSenderID` is the friend's account ID. Both are secret during chat lockdown
  (`SecretInChatMessagingLockdown`), as for character whispers.
- The game's own reply (`ChatFrameUtil.SendBNetTell`, `ChatFrameUtil.lua:402-415`): on the box
  from `ChooseBoxForSend`, `SetTellTarget(token)` then `SetChatType("BN_WHISPER")`. The header
  reads "To <name>:" (`ChatFrameEditBox.lua:670-671`). That is the same two steps our WHISPER
  picks already do.

## Goals

- With the Whispers piece on, a Battle.net whisper in or out puts the friend at the top of the
  whisper list (shared list, same six places), marked unanswered for an incoming one.
- The button shows the friend's name the way the game draws it, with a small blue "BN" tag
  so it can be told apart from a character of the same name.
- A tap sets the box to `BN_WHISPER` with that friend as the target, and lends A as for any
  pick.
- Battle.net entries survive a reload and a new login, like character entries (owner,
  2026-12-21). What is saved is the friend's BattleTag (`Name#1234`, from
  `C_BattleNet.GetAccountInfoByID(bnSenderID).battleTag`, `BattleNetDocumentation.lua:100, 496`),
  in this character's own saved file (`PocketEssentialsCharDB`, never the account-wide file that
  goes with a debug log). The game's name token is never saved: it is only good for one login,
  and a stale one could point at nobody, or at someone else. When the list is drawn, each saved
  BattleTag is looked up among your Battle.net friends (`C_BattleNet.GetFriendAccountInfo`,
  `:148`) for a fresh token; a BattleTag no longer on your friends list is drawn greyed out and
  cannot be tapped.

## Not in this build

- Battle.net friends who never whispered you (a friends list picker).
- "Title friends" (friends the game's own Reply turns into a character whisper, `ChatFrameUtil.lua:395-406`): our tap sends them a Battle.net whisper instead. It still reaches the right person.
- Anything about the stuck chat or the "next message goes to" line.

## Negative cases

- A whisper whose name or account ID is secret (chat lockdown, in a fight in an instance) is
  skipped with "Battle.net whisper skipped: secret or unreadable".
- A friend who went offline: the tap still sets the target; the game itself then says the
  friend is offline. No error from us.
- The token is never lowercased, cut or saved; entries are matched by BattleTag.
- Battle.net is not connected, or the friends list has not loaded yet: saved friends are drawn
  greyed out until it answers; no error.
- With the Whispers piece off, neither Battle.net event is registered.
- No name, token or message text in the Debug log ("Battle.net whisper noted (incoming)").

## How

- `Chat.lua`: register the two BN events with the Whispers piece; OnWhisper reads arg 2 and
  arg 13 for them; entries get `bn = true` and `battleTag` and share the saved list; the token
  is looked up at draw time; `CanAddress` / `OpenChatTo` learn `BN_WHISPER`; the button label
  draws the token unescaped (only for `bn` entries) plus the tag.
- Tests: stand-in BN events; tap sets `BN_WHISPER` + target; `charDB` holds the BattleTag and
  never a `|K` token; after a reload the entry finds its friend again; an unknown BattleTag is
  greyed out; secret payload skipped; piece Off registers nothing.
- API check (`wow-api-verify`) for the two events and their payload, logged in
  `docs/ARCHITECTURE.md`. Unverified: that a `|K` token draws as the name on our own button
  (engine behaviour; worst case the button shows a code like `|Kq12|k`, and the next build
  labels it "Battle.net friend" instead; the reply itself still works).

## Device check

Have a Battle.net friend whisper you. Open the Quick Menu: their name is at the top of the
whispers with the mark and the badge. Tap it, press A, type, send: the friend gets it, and the
chat shows "To <name>:". Then tap **Say** and send: it goes to Say. Reload, open the Quick
Menu: the friend is still there, and a tap still reaches them.
