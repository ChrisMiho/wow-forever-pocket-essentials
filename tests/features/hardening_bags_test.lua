-- 0.26.0 hardening, item H3 (spec 2026-12-15-0.26.0-hardening): switch-off steps each guarded.
-- Bags.lua FeatureOff runs every step on its own, so one that fails does not skip the rest;
-- RestoreScaleNow forgets the game's own scale only once it was put back; Chat.lua
-- TypeKeyDisarm gives the A button back before it hides the prompt.
-- Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local JUNK_ATLAS = "bags-junkcoin"
local SIZES = { 16, 12, 12, 10, 10 }

local function sortButton(c)
    local rec = c:find(function(r) return r.addonFile ~= nil and r.type == "Button" and T.labelOf(r.frame) == "Sort"
        and r.frame:GetParent() == c.UIParent end)
    check(rec, "no Sort button was made")
    return rec.frame
end

-- How many junk coins are on screen.
local function coinCount(c)
    local n = 0
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile and not rec.blizzard then
            for _, region in ipairs(rec.regions or {}) do
                if region.GetAtlas and region:GetAtlas() == JUNK_ATLAS and region:IsVisible() then n = n + 1 end
            end
        end
    end
    return n
end

-- Both bag features on, the bag built with one grey item worth selling.
local function newBags(o)
    local c = T.new({ on = { "bags", "bagWindow" }, gamepadUI = o.gamepadUI, setup = function(cc)
        cc.world.cvars.combinedBags = o.cvar
        for i, n in ipairs(SIZES) do cc.world.bagSizes[i - 1] = n end
    end })
    c:buildBag(SIZES)
    c.world.bags[0][1] = { itemID = 9001, name = "Item 9001", quality = 0, price = 5, count = 1 }
    return c, c.PE
end

-- Makes every show or hide of a frame raise until the returned function is called.
local function breakShowHide(frame)
    local saved = { Show = frame.Show, Hide = frame.Hide, SetShown = frame.SetShown }
    for name in pairs(saved) do
        frame[name] = function() error("test: " .. name .. " refused") end
    end
    return function()
        for name, fn in pairs(saved) do frame[name] = fn end
    end
end

-- Spec H3: "one failure does not skip the rest (the combinedBags put-back above all)".
test("hardening: a failing first step at switch-off still takes the coins away and puts the bag setting back", function()
    local c, PE = newBags({ cvar = "0" })
    c:openBag()
    c:advance(0.5)
    check(coinCount(c) > 0, "no coin before the switch-off")
    eq(#PE.reloadReasons, 1, "a reload asked for while on")
    PE:SetModuleEnabled("bags", false)
    c:advance(0.5)
    -- The Sort tab is hidden first; make that fail.
    local mend = breakShowHide(sortButton(c))
    PE:SetModuleEnabled("bagWindow", false)
    mend()
    c:advance(0.5)
    check(#c:problems() > 0, "the broken step raised no error")
    eq(coinCount(c), 0, "coins left on screen")
    eq(#PE.reloadReasons, 0, "a reload is still asked for")
    c:fire("PLAYER_LOGOUT")
    eq(#c:callsTo("C_CVar.SetCVar"), 0, "the combined bag was still written at logout")
    eq(c.world.cvars.combinedBags, "0")
end)

-- Spec H3: "RestoreScaleNow: forget the saved scale only after it was put back".
test("hardening: when putting the bag's scale back fails, the game's own scale is not forgotten", function()
    local c, PE = newBags({ cvar = "1", gamepadUI = true })
    PE:GetModule("bagWindow").opts.size = "large"
    c:openBag()
    c:advance(0.5)
    eq(c.bagFrame:GetScale(), 1.25)
    PE:SetModuleEnabled("bags", false)
    c:advance(0.5)
    local frame = c.bagFrame
    local setScale = frame.SetScale
    frame.SetScale = function() error("test: SetScale refused") end
    PE:SetModuleEnabled("bagWindow", false)
    frame.SetScale = setScale
    c:advance(0.5)
    check(#c:problems() > 0, "the broken step raised no error")
    eq(frame:GetScale(), 1.25, "the scale changed although SetScale failed")
    -- On and off again: the game's own scale (1) is still known, so it goes back to 1.
    PE:SetModuleEnabled("bagWindow", true)
    c:advance(0.5)
    eq(frame:GetScale(), 1.25, "switched on again")
    PE:SetModuleEnabled("bagWindow", false)
    c:advance(0.5)
    eq(frame:GetScale(), 1, "the game's own scale was not put back")
end)

---------------------------------------------------------------------------
-- Chat.lua TypeKeyDisarm
---------------------------------------------------------------------------

local function walk(c, w, fn, seen)
    seen = seen or {}
    if seen[w] then return end
    seen[w] = true
    fn(w)
    local st = c._state(w)
    for _, ch in ipairs(st.children) do walk(c, ch, fn, seen) end
    if st.scrollChild then walk(c, st.scrollChild, fn, seen) end
end

local function buttonLabelled(c, label)
    local found
    walk(c, rawget(c.env, "PocketEssentialsChatPanel"), function(w)
        if not found and c._state(w).type == "Button" and w:IsVisible() and T.labelOf(w) == label then found = w end
    end)
    check(found, "no visible button labelled " .. label)
    return found
end

-- The "Press A to type" prompt frame, or nil.
local function promptFrame(c)
    for _, ch in ipairs(c._state(c.env.UIParent).children) do
        for _, r in ipairs(c._state(ch).regions) do
            if c._state(r).type == "FontString" and r:GetText() == "Press A to type" then return ch end
        end
    end
end

-- Spec H3: "TypeKeyDisarm: clear the override binding before hiding the prompt."
test("hardening: chat: a prompt that fails to hide still gives the A button back", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    local owner = rawget(c.env, "PocketEssentialsChatKeyOwner")
    local function bound() local b = c._state(owner).bindings return b and b.PAD1 or nil end
    c:click(PE.Hub.button)
    c:advance(0.2)
    c:click(buttonLabelled(c, "Say"))
    eq(bound(), "command:OPENCHAT")
    local prompt = promptFrame(c)
    check(prompt and prompt:IsShown(), "no prompt shown")
    local mend = breakShowHide(prompt)
    c.env.ChatFrameUtil.OpenChat(nil) -- the player's press runs the game's binding
    mend()
    check(#c:problems() > 0, "the broken hide raised no error")
    eq(bound(), nil, "the A button is still lent after chat opened")
end)

return { known = KNOWN_FAILURES }
