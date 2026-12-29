local ADDON_NAME, PE = ...

-- Tap a teammate to target (0.32.0, option teamTaps "Tap a teammate to target"; spec
-- docs/superpowers/specs/2026-12-28-0.32.0-healer-taps-and-dispel.md, §2): over each teammate box
-- lies one button of the game's own kind for unit buttons, so a tap on a box targets that
-- teammate, in a fight too. These are the addon's first secure frames.
--
--   PE.TeamTaps.Sync()    called by TeamBoxes.lua after a start, a stop, a placing and a group
--                         change, and by the option's row: the buttons are made (once), placed,
--                         handed to the game's unit watch or taken from it, as the option, the
--                         boxes and the group ask. In a fight nothing is done: one wish waits
--                         for its end (PE:RunOutOfCombat).
--   PE.TeamTaps.Status()  want, made, why: the option is On and the boxes run; the buttons are
--                         made; and, when they could not be, why (the self-check, Checks.lua).
--
-- It is part of Controller layout (error key "ctrlLayout"; debug lines under "party", each
-- starting "taps:") and sits on the teammate boxes (TeamBoxes.lua), which run on Slim bars.
-- With the option Off since login no frame is made and nothing is registered; this file listens
-- to no event of its own and nothing ticks.
--
-- What the device probe showed, and the rule that follows: a plain frame of ours that carries a
-- unit button counts as protected, and the boxes are shown and hidden in fights. So each button's
-- parent is UIParent and its one anchor is UIParent's BOTTOMLEFT with plain numbers from the plan
-- (TeamBoxes.Spot, the same spot as its box). Never a child of a box, never anchored to one, and
-- nothing of ours is a child of a button or anchored to one.
--
-- Who shows and hides a button: the game. RegisterUnitWatch shows it while its unit is there and
-- hides it while not, in a fight too (a teammate who joins or leaves). In a raid the boxes hide,
-- so the buttons are taken from the unit watch and hidden, out of a fight; a change to a raid in a
-- fight leaves them until it ends.
--
-- Never in a fight on these buttons: Show, Hide, SetShown, SetPoint, ClearAllPoints, SetSize,
-- SetWidth, SetParent, SetAttribute, EnableMouse, RegisterForClicks, SetFrameLevel,
-- SetFrameStrata, SetScale, RegisterUnitWatch, UnregisterUnitWatch. All of them are in SyncNow and
-- Make below, which run only out of a fight. Switched On in a fight, nothing is made until it
-- ends; switched Off in a fight, a tap still targets until it ends.
--
-- Where the facts come from (paths under Interface/AddOns/ of the forever branch, build
-- 1.60.1.71091; DOC/ = Blizzard_APIDocumentationGenerated/):
--   * SecureUnitButtonTemplate: Blizzard_FrameXML/SecureTemplates.xml:21-25; its click is
--     SecureUnitButton_OnClick (SecureTemplates.lua:841-886), which runs the action for every
--     click the button gets, so the button takes "LeftButtonUp" only. The action "target" calls
--     TargetUnit(unit) (:506-519); a unit that is not there does nothing (:719). The attribute
--     "*type1" is the left button's action with any modifier.
--   * RegisterUnitWatch, UnregisterUnitWatch: Blizzard_RestrictedAddOnEnvironment/
--     SecureStateDriver.lua:36-49; the watch shows and hides every 0.2 s and at
--     GROUP_ROSTER_UPDATE (:58-80, :139-142). Both write an attribute on the game's own manager.
--   * Protected (DOC, IsProtectedFunction): Show, Hide, SetShown, SetFrameLevel, SetFrameStrata,
--     SetScale, SetPoint, ClearAllPoints, SetSize, SetParent, EnableMouse, RegisterForClicks.
--     SetAttribute is not flagged there and is treated as refused in a fight all the same.
--     SetScript and HookScript are not protected; PostClick is a Button script
--     (Blizzard_SharedXML/UI.xsd:418).
--   * UnitIsUnit(unit1, unit2): DOC/UnitDocumentation.lua:2410; its answer is hidden while the
--     game restricts the comparison of units (SecretWhenUnitComparisonRestricted).
-- Not proven off the device (docs/ARCHITECTURE.md, Unverified API): that the unit watch shows and
-- hides our button in a fight, that the click reaches the target action with this client's
-- click bindings, and that the target is already the tapped teammate when PostClick runs (if
-- the game changes it a moment later, a line "target not changed" is a false alarm).

local type, ipairs, pcall, tostring = type, ipairs, pcall, tostring

local Taps = {}
PE.TeamTaps = Taps

local KEY = "ctrlLayout"           -- the error key: part of Controller layout
local LOG = "party"                -- the debug lines' key, as the teammate boxes'
local WISH = "ctrlLayout:teamTaps" -- the one wish that waits for a fight's end
local OPTION = "teamTaps"
local ABOVE = 10                   -- frame levels above the box: over both tap guards, under our windows
local TAPS_EACH = 20               -- a unit's first taps are each said; after that every tenth
local TEMPLATE = "SecureUnitButtonTemplate"

local UNITS = { "party1", "party2", "party3", "party4" }
-- What a wish that waits for a fight's end will do, for its log line.
local WAITS = { made = "the buttons are made then", on = "the taps start then", moved = "the buttons move then" }

local buttons = {}     -- [i] = { frame, unit, taps, l, b, w, h, level }
local made = false     -- the four buttons are there
local refused          -- why they could not be made (until a reload)
local watched = false  -- the buttons are with the game's unit watch
local hiding = false   -- our own Hide runs (its OnHide is not the game's doing)
local waitSaid         -- what the last "waits for the fight to end" line was about
local logged = {}      -- [text] = true: said once this session

-- Read only, for the offline tests and for looking around in /dump.
Taps.view = { buttons = buttons }

local function Note(text)
    if PE.debugOn then PE:Debug(LOG, "taps: " .. text) end
end

local function Once(text)
    if logged[text] then return end
    logged[text] = true
    Note(text)
end

-- The option: On only when saved 1 (the layout's options, or the saved file before they load).
local function OptionOn()
    local layout = PE.ControllerLayout
    local o = type(layout) == "table" and layout.opts or nil
    if type(o) ~= "table" then
        local db = PE.db
        o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout or nil
    end
    return type(o) == "table" and o[OPTION] == 1
end

-- One function of the teammate boxes (looked up when asked), or nothing.
local function Team(name, ...)
    local team = PE.TeamBoxes
    local fn = type(team) == "table" and team[name] or nil
    if type(fn) ~= "function" then return nil end
    return fn(...)
end

-- What is asked for now: want (the option On and the boxes run) and watch (and not in a raid:
-- alone or in a party the game shows a button only while its unit is there).
local function Asked()
    local want = OptionOn() and Team("Active") == true
    return want, want and Team("Group") ~= "raid"
end

-- One call the game may refuse: true, or false with its name and error in the log.
local function Try(what, fn, ...)
    if type(fn) ~= "function" then
        Once(what .. " refused: missing on this client")
        return false, "missing on this client"
    end
    local ok, err = pcall(fn, ...)
    if not ok then Once(what .. " refused: " .. tostring(err)) end
    return ok, err
end

local function Where()
    return PE:InCombat() and "in a fight" or "out of one"
end

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- 0.32.1: whether the tap did its work, for the log: is the target that teammate now? Asked out
-- of a fight only (in a fight the game may hide the answer of a comparison of two units, so
-- nothing is compared then and the line ends "in a fight" as before). In pcall; a hidden answer
-- is tested first and never compared or printed.
local function Landed(unit)
    if PE:InCombat() then return "in a fight" end
    local same = UnitIsUnit
    if type(same) ~= "function" then return "out of one, target not known" end
    local ok, is = pcall(same, "target", unit)
    if not ok or IsSecret(is) then return "out of one, target not known" end
    return is == true and "out of one, target changed" or "out of one, target not changed"
end

local function Tapped(b)
    b.taps = b.taps + 1
    if PE.debugOn and (b.taps <= TAPS_EACH or b.taps % 10 == 0) then
        Note("tap on " .. b.unit .. " (" .. b.taps .. "), " .. Landed(b.unit))
    end
end

-- The game showed or hid a button (the unit watch): said once for each unit, kind and place.
local function Seen(b, what)
    if hiding then return end
    Once(b.unit .. " " .. what .. " by the game (" .. Where() .. ")")
end

---------------------------------------------------------------------------
-- Making (once, out of a fight)
---------------------------------------------------------------------------

local function MakeOne(i)
    local ok, f = Try("CreateFrame", CreateFrame, "Button", nil, UIParent, TEMPLATE)
    if not ok then return nil, "CreateFrame: " .. tostring(f) end
    if type(f) ~= "table" then return nil, "CreateFrame gave no frame" end
    local b = { frame = f, unit = UNITS[i], taps = 0 }
    local err
    ok, err = Try("Hide", f.Hide, f)
    if ok then ok, err = Try("SetAttribute", f.SetAttribute, f, "unit", b.unit) end
    if ok then ok, err = Try("SetAttribute", f.SetAttribute, f, "*type1", "target") end
    if ok then ok, err = Try("RegisterForClicks", f.RegisterForClicks, f, "LeftButtonUp") end
    if ok then ok, err = Try("SetFrameStrata", f.SetFrameStrata, f, "MEDIUM") end
    -- After the game's own click: only counts the tap (0.32.1: and, out of a fight, reads whether
    -- the target is that teammate now). No PreClick.
    if ok then ok, err = Try("SetScript", f.SetScript, f, "PostClick", PE:Wrap(KEY, function() Tapped(b) end)) end
    if ok then ok, err = Try("HookScript", f.HookScript, f, "OnShow", PE:Wrap(KEY, function() Seen(b, "shown") end)) end
    if ok then ok, err = Try("HookScript", f.HookScript, f, "OnHide", PE:Wrap(KEY, function() Seen(b, "hidden") end)) end
    if not ok then
        pcall(f.Hide, f)
        return nil, tostring(err)
    end
    return b
end

local function Make()
    local fresh = {}
    for i = 1, #UNITS do
        local b, why = MakeOne(i)
        if not b then
            refused = why or "not made"
            for _, other in ipairs(fresh) do pcall(other.frame.Hide, other.frame) end
            Note("not made: " .. refused)
            return false
        end
        fresh[i] = b
    end
    for i, b in ipairs(fresh) do buttons[i] = b end
    made = true
    Note(#buttons .. " buttons made")
    return true
end

---------------------------------------------------------------------------
-- Sync
---------------------------------------------------------------------------

-- Whether button b stands where box i stands now (and so high).
local function InPlace(b, l, bottom, w, h, level)
    return b.l == l and b.b == bottom and b.w == w and b.h == h and b.level == level
end

-- What would change now, or nil: "made", "on", "off" or "moved".
local function Pending()
    local want, watch = Asked()
    if not made then
        if want and not refused then return "made" end
        return nil
    end
    if watch ~= watched then return watch and "on" or "off" end
    if watch then
        for i, b in ipairs(buttons) do
            local l, bottom, w, h, level = Team("Spot", i)
            if l and not InPlace(b, l, bottom, w, h, level) then return "moved" end
        end
    end
    return nil
end

-- Why the buttons are off, for the log.
local function WhyOff()
    if not OptionOn() then return "switched Off" end
    if Team("Active") ~= true then return "the teammate boxes are off" end
    return "in a raid"
end

-- Everything that makes, moves, sizes, shows, hides or registers a button. Out of a fight only:
-- Taps.Sync hands it to PE:RunOutOfCombat.
local function SyncNow()
    waitSaid = nil
    if PE:InCombat() then return end -- never reached this way; nothing here may run in a fight
    local want, watch = Asked()
    if want and not made and not refused then Make() end
    if not made then return end
    if watch then
        for i, b in ipairs(buttons) do
            local l, bottom, w, h, level = Team("Spot", i)
            if l and not InPlace(b, l, bottom, w, h, level) then
                local f = b.frame
                Try("ClearAllPoints", f.ClearAllPoints, f)
                Try("SetPoint", f.SetPoint, f, "BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, bottom)
                Try("SetSize", f.SetSize, f, w, h)
                Try("SetFrameLevel", f.SetFrameLevel, f, level + ABOVE)
                b.l, b.b, b.w, b.h, b.level = l, bottom, w, h, level
            end
        end
    end
    if watch and not watched then
        watched = true
        for _, b in ipairs(buttons) do Try("RegisterUnitWatch", RegisterUnitWatch, b.frame) end
        Note("on: a tap on a box targets that teammate")
    elseif not watch and watched then
        watched = false
        hiding = true
        for _, b in ipairs(buttons) do
            Try("UnregisterUnitWatch", UnregisterUnitWatch, b.frame)
            Try("Hide", b.frame.Hide, b.frame)
        end
        hiding = false
        Note("off: " .. WhyOff())
    end
end

-- The public functions are set by string key, as in TeamBoxes.lua.
Taps["Sync"] = function()
    local what = Pending()
    if not what then return end
    if PE:InCombat() and waitSaid ~= what then
        waitSaid = what
        Note("waits for the fight to end (" .. (what == "off" and WhyOff() or WAITS[what]) .. ")")
    end
    PE:RunOutOfCombat(WISH, SyncNow)
end

Taps["Status"] = function()
    local want = Asked()
    return want, made, refused
end
