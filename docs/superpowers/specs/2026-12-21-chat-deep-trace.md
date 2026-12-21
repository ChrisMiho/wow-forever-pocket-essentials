# Chat deep trace (0.30.3)

Status: approved by the owner on 2026-12-21 ("Tim and I will be playing lots over break, many
opportunities to catch this error i hope, i think that would be smart"). Same download as the
other two 0.30.3 specs. Not yet tested on a device.

## Why

Chat on the gamepad still sometimes stops sending until a reload, also out of fights
(`docs/12-20-tim-feedback`). The Chat trace (0.28.0) writes each step of the chat box a moment
*before* the game's own code runs, and nothing in between. With the Gamepad UI the box never
hides (`ChatFrameEditBox.lua:561-571`: ClearChat only clears the text), so the stuck check,
which runs when the box hides, never ran. The probe does not fit: it asks whether a call is
allowed, and nothing was refused. What is missing is the state of the game's controller code
around the chat window over time.

## Goals

All of it only while **Chat trace** is On (Help tab) and the Debug log is on; nothing new
registers, hooks or ticks otherwise. Read only: no Show, Hide, focus, binding or write to a
Blizzard table.

1. **A snapshot line**, one line under 200 characters, of what matters to chat:
   the box's chat type and sticky type (kinds only), whether it has the keyboard focus, is
   shown, is the game's active and last active chat box, whether the chat window is in the
   controller's list (`shownFrames`), which window the controller has focused (`chat`, `none`
   or the other frame's name), whether the controller has the UI focused (`isUIFocused`),
   whether the chat footer is up, what A (PAD1) and X (PAD3) are bound to, whether the chat
   menu or the Chat Channels window is open, and whether anything is typed (yes or no, never
   the text).
2. **After each step**: one frame after each chat box step (shown, hidden, focus gained, focus
   lost, sent) and after A opened chat, a line `after <step>: <snapshot>`, so each step has a
   before and an after.
3. **While chat is in use**: once a second while the box has the focus, or the controller still
   holds the chat window, or the footer is up, the snapshot is taken and written only if it
   changed (`now: <snapshot>`). It stops 5 s after none of those is true.
4. **Stuck signs**, written as `STUCK SIGN: ...` lines, nothing said in chat:
   - focus comes back while the controller still holds the chat window;
   - 1 s after focus is lost, the box has no focus but the controller still holds the window or
     the footer is still up (not while the chat menu or the Chat Channels window is open).
   The existing stuck check on hide is unchanged.

## Not in this build

- Button presses: the game gives addons no event for gamepad buttons; they are read from what
  the snapshot changes.
- A fix for the stuck state. This build only maps it.

## Negative cases

- Chat trace Off: no new timer, no new line, no new callback.
- Debug log off: no timer runs (the snapshot is only for the log).
- Every read is guarded; an unreadable value reads `?`; a hidden (secret) value reads `hidden`.
- No chat text, no names, no whisper targets in any line.
- The once-a-second look never runs two at a time and stops when the trace goes Off.

## Device check

Help tab: Chat trace On (Tim's is already On). Play as usual. When chat stops sending, tap the
PE button, then **Flag this**, then reload, and send the saved file the same day (the log keeps
the newest lines). `read-log.sh <file> --grep "chat:"` shows the steps; the `STUCK SIGN` and
`after` lines around the Flag line are the map.
