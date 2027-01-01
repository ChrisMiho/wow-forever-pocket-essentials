-- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md §5): the Quick Menu's fifth piece,
-- "Dungeon reset" (Chat.lua, DR). One button, Reset dungeons, that works only when the game
-- itself would offer the reset (outside an instance; in a group only for the leader) and not in
-- a fight. 0.33.4: the game's own box is never opened (on the device that gave a refused
-- action); the button asks for a second tap, and that tap calls ResetInstances.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local POPUP = "CONFIRM_RESET_INSTANCES"

local function panelOf(c) return rawget(c.env, "PocketEssentialsChatPanel") end

local function walk(c, w, fn, seen)
    seen = seen or {}
    if seen[w] then return end
    seen[w] = true
    fn(w)
    local st = c._state(w)
    for _, ch in ipairs(st.children) do walk(c, ch, fn, seen) end
    if st.scrollChild then walk(c, st.scrollChild, fn, seen) end
end

local function resetRow(PE)
    for _, opt in ipairs(PE.modules.chat.options) do
        if opt.label == "Dungeon reset" then return opt end
    end
    error("no Quick Menu row Dungeon reset", 2)
end

local function debugLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local at = line:find(" chat: ", 1, true)
        if at and at <= 14 then out[#out + 1] = line:sub(at + 7) end
    end
    return out
end

local function hasLine(c, text)
    for _, l in ipairs(debugLines(c)) do if l == text then return true end end
    return false
end

-- A client with the Debug log on and the given pieces switched on through their rows.
local function client(pieces)
    local c, PE = T.new({ saved = { debug = { on = true } } })
    for _, name in ipairs(pieces or { "reset" }) do
        PE.Chat.SetPiece(name, true)
        c:advance(0.1)
    end
    return c, PE
end

local function tapHub(c, PE)
    c:click(PE.Hub.button)
    c:advance(0.2)
end

local function shownTexts(c)
    local out = {}
    walk(c, panelOf(c), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and r:IsVisible() and st.text and st.text ~= "" then out[st.text] = r end
        end
    end)
    return out
end

local function resetButton(c)
    local found
    walk(c, panelOf(c), function(w)
        if c._state(w).type == "Button" and w:IsVisible() and T.labelOf(w) == "Reset dungeons" then found = w end
    end)
    return found
end

local function popups(c) return #c:callsTo("StaticPopup_Show") end
local function resets(c) return #c:callsTo("ResetInstances") end

-- The button after a first tap: it reads "Tap again to reset".
local function confirmButton(c)
    local found
    walk(c, panelOf(c), function(w)
        if c._state(w).type == "Button" and w:IsVisible() and T.labelOf(w) == "Tap again to reset" then found = w end
    end)
    return found
end

-- Both taps of an allowed reset.
local function tapTwice(c)
    c:click(resetButton(c))
    c:advance(0.1)
    c:click(confirmButton(c))
    c:advance(0.1)
end

test("reset row: Off, experimental, out of the setup guide; the guide's Yes leaves it Off", function()
    local c, PE = T.new({})
    local row = resetRow(PE)
    eq(row.get(PE.modules.chat), 0)
    eq(row.experimental, true)
    eq(row.guide, false)
    check(type(row.help) == "string" and row.help ~= "", "no help text")
    eq(PE.modules.chat.opts.qmReset, nil, "saved before a tap")
    PE.modules.chat.guideSwitch(PE.modules.chat, true)
    c:advance(0.1)
    check(PE.modules.chat.opts.qmReset ~= 1, "the setup guide switched Dungeon reset on")
    check(PE.modules.chat.opts.qmTalk == 1, "the guide's Yes did not switch Talk in on")
    c:assertClean()
end)

test("reset alone: opens the window with the heading Dungeons and one Reset dungeons button", function()
    local c, PE = client()
    check(PE:IsModuleEnabled("chat"), "Dungeon reset alone did not switch the Quick Menu on")
    tapHub(c, PE)
    check(panelOf(c) and panelOf(c):IsShown(), "the window did not open")
    local shown = shownTexts(c)
    check(shown["Dungeons"], "no heading Dungeons")
    local btn = resetButton(c)
    check(btn, "no Reset dungeons button")
    eq(btn.peStyle, "normal")
    for _, head in ipairs({ "Talk in", "Whispers", "Mount", "Quick messages: to Say" }) do
        check(not shown[head], "drawn with its piece off: " .. head)
    end
    eq(popups(c), 0, "the box opened by itself")
    c:assertClean()
end)

test("reset allowed: the first tap asks for a second, the second resets and closes; the game's box is never opened", function()
    local c, PE = client()
    tapHub(c, PE)
    c:click(resetButton(c))
    c:advance(0.1)
    check(panelOf(c):IsShown(), "the window closed on the first tap")
    eq(resets(c), 0, "reset on the first tap")
    check(resetButton(c) == nil, "the button still reads Reset dungeons")
    local again = confirmButton(c)
    check(again, "no Tap again to reset")
    eq(again.peStyle, "warn")
    check(hasLine(c, "dungeon reset: asked to confirm"), table.concat(debugLines(c), " / "))
    c:click(again)
    c:advance(0.1)
    check(not panelOf(c):IsShown(), "the Quick Menu stayed open")
    eq(resets(c), 1)
    eq(popups(c), 0, "the game's box was opened")
    check(hasLine(c, "dungeon reset: asked of the game"), table.concat(debugLines(c), " / "))
    eq(#T.chatLines(c), 0, "a chat line of our own")
    c:assertClean()
end)

test("reset: a first tap is forgotten when the window closes", function()
    local c, PE = client()
    tapHub(c, PE)
    c:click(resetButton(c))
    c:advance(0.1)
    check(confirmButton(c), "no Tap again to reset")
    tapHub(c, PE) -- closes
    tapHub(c, PE)
    check(resetButton(c), "the button does not read Reset dungeons again")
    check(confirmButton(c) == nil, "still asking for the second tap")
    eq(resets(c), 0)
    c:assertClean()
end)

test("reset: walking into a dungeon between the two taps stops the reset", function()
    local c, PE = client()
    tapHub(c, PE)
    c:click(resetButton(c))
    c:advance(0.1)
    c.world.instance = true
    c:click(confirmButton(c))
    c:advance(0.1)
    eq(resets(c), 0)
    eq(resetButton(c).peStyle, "disabled")
    c:assertClean()
end)

test("reset allowed: in a group as its leader", function()
    local c, PE = client()
    c.world.group, c.world.groupLeader = "party", true
    tapHub(c, PE)
    eq(resetButton(c).peStyle, "normal")
    tapTwice(c)
    eq(resets(c), 1)
    eq(popups(c), 0)
    c:assertClean()
end)

-- Negative cases: each draws the button dimmed with the reason in the heading; a tap prints the
-- reason once, keeps the window open and opens nothing.
local CASES = {
    { what = "inside an instance", head = "Dungeons: from outside only", log = "inside an instance",
      line = "Leave the dungeon first: the game resets dungeons from outside.",
      set = function(c) c.world.instance = true end },
    { what = "in a group, not the leader", head = "Dungeons: leader only", log = "in a group, not the leader",
      line = "Only the group leader can reset dungeons.",
      set = function(c) c.world.group, c.world.groupLeader = "party", false end },
    { what = "in a raid, not the leader", head = "Dungeons: leader only", log = "in a group, not the leader",
      line = "Only the group leader can reset dungeons.",
      set = function(c) c.world.group = "raid" end },
    { what = "in a fight", head = "Dungeons: after the fight", log = "in a fight",
      line = "In a fight: try again when it ends",
      set = function(c) c:enterCombat() end },
}

for _, case in ipairs(CASES) do
    test("reset not offered: " .. case.what, function()
        local c, PE = client()
        case.set(c)
        tapHub(c, PE)
        check(panelOf(c):IsShown(), "the window did not open")
        check(shownTexts(c)[case.head], "no heading " .. case.head)
        local btn = resetButton(c)
        eq(btn.peStyle, "disabled")
        c:click(btn)
        c:advance(0.1)
        eq(popups(c), 0, "the game's box opened")
        eq(resets(c), 0)
        eq(T.chatLines(c), { case.line })
        check(panelOf(c):IsShown(), "the window closed on a refused tap")
        check(hasLine(c, "dungeon reset: not offered (" .. case.log .. ")"), table.concat(debugLines(c), " / "))
        if case.what == "in a fight" then c:leaveCombat() end
        eq(#PE.errors, 0)
        c:assertClean()
    end)
end

test("reset: the state is read on the tap, not only when drawn", function()
    -- Drawn outside, then the player walks in with the window open: the tap is refused.
    local c, PE = client()
    tapHub(c, PE)
    eq(resetButton(c).peStyle, "normal")
    c.world.instance = true
    c:click(resetButton(c))
    c:advance(0.1)
    eq(resets(c), 0)
    eq(resetButton(c).peStyle, "disabled", "the refused tap did not draw the button again")
    -- Nothing redraws on its own: leaving the instance with the window open changes nothing
    -- until the next tap or opening.
    c.world.instance = false
    c:advance(5)
    eq(resetButton(c).peStyle, "disabled")
    c:click(resetButton(c))
    c:advance(0.1)
    check(confirmButton(c), "the tap outside did not ask for the second tap")
    eq(resets(c), 0)
    c:assertClean()
end)

-- 0.33.2: one line for the mount square, Reset dungeons and "Flag this", so the window is
-- shorter and does not scroll for them.
local function mountSquare(c)
    local found
    walk(c, panelOf(c), function(w)
        if c._state(w).type == "Button" and w:IsVisible() and w.peSlotIcon then found = w end
    end)
    return found
end

local function flagButton(c)
    local found
    walk(c, panelOf(c), function(w)
        if c._state(w).type == "Button" and w:IsVisible() and T.labelOf(w) == "Flag this" then found = w end
    end)
    return found
end

test("reset: on the mount square's line with Flag this, and Off draws nothing", function()
    local c, PE = client({ "mount", "reset" })
    -- 0.33.4: the square is drawn beside other pieces only when the character owns a mount.
    rawset(c.env, "C_MountJournal", {
        GetMountIDs = function() return { 11 } end,
        GetMountInfoByID = function(id) return "Brown Horse", 5011, 1011, false, true, 1, false, false, nil, false, true, id end,
        SummonByID = function() end, Dismiss = function() end,
    })
    tapHub(c, PE)
    local shown = shownTexts(c)
    -- 0.33.3: one heading for the line (two ran together on the device).
    check(shown["Mount and dungeons"], "no heading Mount and dungeons")
    -- ("Mount" is the mount button's own word since 0.35.0.)
    check(not shown["Dungeons"], "a second heading on the shared line")
    local sq, btn, flag = mountSquare(c), resetButton(c), flagButton(c)
    check(sq and btn and flag, "the square, Reset dungeons or Flag this is missing")
    local sl, sr, st, sb = c._rect(sq)
    local bl, br, bt, bb = c._rect(btn)
    local fl, _, ft, fb = c._rect(flag)
    eq(bt, st, "Reset dungeons is not level with the square") eq(bb, sb, "not the square's height")
    eq(ft, st, "Flag this is not level with the square") eq(fb, sb, "Flag this is not the square's height")
    check(sr < bl and br < fl, "the three overlap or are out of order")
    -- No name beside the square on the shared line.
    check(not shown["Brown Horse"], "the mount's name is drawn on the shared line")
    local shared = panelOf(c):GetHeight()
    tapHub(c, PE) -- closes
    PE.Chat.SetPiece("reset", false)
    c:advance(0.1)
    tapHub(c, PE)
    check(not shownTexts(c)["Dungeons"], "the heading stays with the piece off")
    check(resetButton(c) == nil, "the button stays with the piece off")
    -- With Dungeon reset Off the mount line and Flag this each have a line again: the window
    -- with all three on one line is the shorter one.
    check(shared < panelOf(c):GetHeight(), "the shared line did not make the window shorter")
    c:assertClean()
end)

-- 0.35.0 (spec 4): with Dungeon reset On the line is three equal buttons, one chip wide each.
local function threeButtonClient(logOff)
    local c, PE
    if logOff then
        c, PE = T.new({})
        for _, name in ipairs({ "mount", "reset" }) do PE.Chat.SetPiece(name, true) c:advance(0.1) end
    else
        c, PE = client({ "mount", "reset" })
    end
    rawset(c.env, "C_MountJournal", {
        GetMountIDs = function() return { 11 } end,
        GetMountInfoByID = function(id) return "Brown Horse", 5011, 1011, false, true, 1, false, false, nil, false, true, id end,
        SummonByID = function() end, Dismiss = function() end,
    })
    return c, PE
end

test("quick menu 0.35: with Dungeon reset On the line is three buttons of one chip each", function()
    local c, PE = threeButtonClient()
    tapHub(c, PE)
    local sq, btn, flag = mountSquare(c), resetButton(c), flagButton(c)
    check(sq and btn and flag, "a button is missing")
    local chip = PE.UI:Metrics().button * 3.4
    local sl, sr, st, sb = c._rect(sq)
    local bl, br, bt, bb = c._rect(btn)
    local fl, fr, ft, fb = c._rect(flag)
    for _, r in ipairs({ { sl, sr }, { bl, br }, { fl, fr } }) do
        check(math.abs((r[2] - r[1]) - chip) < 0.01, "a button is not one chip wide: " .. (r[2] - r[1]) .. " vs " .. chip)
    end
    check(math.abs((st - sb) - PE.UI:Metrics().button) < 0.01, "not one button high")
    eq({ bt, ft, bb, fb }, { st, st, sb, sb }, "not on one line")
    check(sl < bl and bl < fl, "not in columns 1, 2, 3")
    check(math.abs((bl - sl) - (fl - bl)) < 0.01, "the columns are not evenly spaced")
    -- The picture at the left, the word Mount beside it.
    eq(T.labelOf(sq), "Mount")
    check(sq.peSlotIcon:IsShown(), "no picture")
    local il, ir = c._rect(sq.peSlotIcon)
    check(math.abs(il - sl) < PE.UI:Metrics().button * 0.4 and ir < (sl + sr) / 2, "the picture is not at the left")
    c:assertClean()
end)

test("quick menu 0.35: the mount button says Dismount while mounted", function()
    local c, PE = threeButtonClient()
    c.world.mounted = true
    rawset(c.env, "IsMounted", function() return true end)
    tapHub(c, PE)
    eq(T.labelOf(mountSquare(c)), "Dismount")
    c:assertClean()
end)

test("quick menu 0.35: the Reset dungeons label fits its button, two lines allowed, never cut", function()
    local c, PE = threeButtonClient()
    tapHub(c, PE)
    local btn = resetButton(c)
    eq(c._state(btn.peText).wordWrap, true, "the label cannot wrap")
    check(not T.labelOf(btn):find("...", 1, true), "the label is cut")
    eq(T.labelOf(btn), "Reset dungeons")
    c:assertClean()
end)

test("quick menu 0.35: with the Debug log off the third column is empty and the others do not move", function()
    local c, PE = threeButtonClient()
    tapHub(c, PE)
    local sl, _, st = c._rect(mountSquare(c))
    local bl = c._rect(resetButton(c))
    local c2, PE2 = threeButtonClient(true)
    tapHub(c2, PE2)
    check(flagButton(c2) == nil, "Flag this is drawn with the log off")
    local sl2, _, st2 = c2._rect(mountSquare(c2))
    local bl2 = c2._rect(resetButton(c2))
    eq({ sl2, bl2, st2 }, { sl, bl, st })
    c2:assertClean()
end)

test("quick menu 0.35: with Dungeon reset Off the square is 1.5 by 1.5 with its label, as before", function()
    local c, PE = threeButtonClient()
    PE.Chat.SetPiece("reset", false)
    c:advance(0.1)
    tapHub(c, PE)
    local sq = mountSquare(c)
    local sl, sr, st, sb = c._rect(sq)
    local side = PE.UI:Metrics().button * 1.5
    check(math.abs((sr - sl) - side) < 0.01 and math.abs((st - sb) - side) < 0.01, "the square is not 1.5 by 1.5")
    check(shownTexts(c)["Brown Horse"], "the mount's name is not beside the square")
    check(shownTexts(c)["Mount"], "no Mount heading")
    c:assertClean()
end)

test("reset: the login line names the piece", function()
    local c, PE = client()
    local c2 = T.new({ saved = { debug = { on = true }, enabled = { chat = true },
        options = { chat = { qmCarried = 1, qmReset = 1 } } } })
    check(hasLine(c2, "quick menu: pieces talk=0 whispers=0 quick=0 mount=0 reset=1, trace off, late text note off"), table.concat(debugLines(c2), " / "))
    c:assertClean()
    c2:assertClean()
end)

-- The row on the Quick Menu tab: hidden while Show experimental features is Off (and the piece
-- is Off), drawn with it On, even with every piece off.
local function settingsHas(c, text)
    local found = false
    walk(c, rawget(c.env, "PocketEssentialsSettingsPanel"), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and r:IsVisible() and st.text == text then found = true end
        end
    end)
    return found
end

test("reset row: shown only with Show experimental features On, or while the piece is On", function()
    local c, PE = T.new({})
    PE:OpenSettings("quickmenu")
    c:advance(0.2)
    check(settingsHas(c, "Talk in"), "the Quick Menu tab is not drawn")
    check(not settingsHas(c, "Dungeon reset"), "the experimental row shows with Show experimental features Off")
    PE:CloseSettings()
    PE.db.ui.showExperimental = 1
    PE:OpenSettings("quickmenu")
    c:advance(0.2)
    check(settingsHas(c, "Dungeon reset"), "no Dungeon reset row with Show experimental features On")
    PE:CloseSettings()
    PE.db.ui.showExperimental = 0
    PE.Chat.SetPiece("reset", true)
    c:advance(0.2)
    PE:OpenSettings("quickmenu")
    c:advance(0.2)
    check(settingsHas(c, "Dungeon reset"), "the row is hidden while the piece is On")
    c:assertClean()
end)
