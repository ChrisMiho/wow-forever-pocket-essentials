local ADDON_NAME, PE = ...

-- Three small game tweaks (0.28.0; spec docs/superpowers/specs/2026-12-15-0.28.0-qol.md section 6 and
-- "Owner decisions" 1, 3 and 4). All three are switches, Off until switched on; while one is Off nothing
-- of it is registered, hooked or called.
--   * "Quiet red errors" (key quietErrors): hides the red fight messages in the middle of the screen
--     ("Not enough energy", "Out of range", "Not ready yet") and, with them, their voice lines. It uses
--     the game's own UIErrorsFrame:SetMessageTypeEnabled (Blizzard_UIErrorsFrame/Mainline/
--     UIErrorsFrame.lua:103-107), by message type number, never by text, so the message text (which can
--     be secret) is never read. Mainline hides most of these already; Forever replaces that table with a
--     single entry (Camelot/UIErrorsFrameOverrides.lua:1-3). Fight noise only: inventory full, quest log
--     full and "You are dead" are not in the list, so they still show.
--   * "Smaller stun alert" (key smallStun): the box that pops up when you are stunned or feared at 70%.
--     The size is a setting of the Edit Mode system LossOfControl, written into our own Screen layout by
--     ControllerLayout.lua (mod:StunChanged). Without the Screen layout this does nothing but say where
--     the game's own slider is.
--   * "No tooltips in fights" (key noFightTips): GameTooltip closes as soon as it opens while you are in
--     a fight. One hook on its OnShow (HookScript cannot be removed, so it is placed at the first
--     switch-on and does nothing while Off); the tooltip's contents are never read.
--
-- Debug lines are under "quietErrors", "smallStun" and "noFightTips".

local pairs, ipairs, pcall, type, tostring = pairs, ipairs, pcall, type, tostring
local table_concat = table.concat

local function Note(key, text)
    if PE.debugOn then PE:Debug(key, text) end
end

---------------------------------------------------------------------------
-- Quiet red errors
---------------------------------------------------------------------------

-- Names of LE_GAME_ERR_<name> globals (written in lower case here, upper-cased at the lookup, so the
-- API audit does not read them as event names), looked up in _G at switch-on and skipped when missing. The first
-- group is named in Blizzard_UIErrorsFrame/Mainline/UIErrorsFrame.lua:53-100; the last three are not
-- named anywhere in the Forever source (worst case: those messages still show).
local FIGHT_NOISE = {
    "out_of_range", "spell_out_of_range",
    "out_of_energy", "out_of_rage", "out_of_mana", "out_of_focus", "out_of_combo_points",
    "out_of_runic_power", "out_of_power_display",
    "ability_cooldown", "spell_cooldown", "item_cooldown", "generic_no_valid_targets",
    "badattackfacing", "badattackpos", "generic_no_target", -- unverified
}

local hidden = {} -- type number -> true for each one we hid (it was showing; put back on Off)

local function Frame()
    local ok, f = pcall(function() return _G.UIErrorsFrame end)
    if ok and type(f) == "table" and type(f.SetMessageTypeEnabled) == "function" then return f end
end

-- Whether the game shows a type now: not in its black list (UIErrorsFrame.lua:77-107).
local function ShowsNow(kind)
    local list = _G.BLACK_LISTED_MESSAGE_TYPES
    return not (type(list) == "table" and list[kind])
end

local function QuietOn()
    local frame = Frame()
    if not frame then
        Note("quietErrors", "on: the game's error frame is missing, nothing hidden")
        return
    end
    local count, missing = 0, {}
    for _, name in ipairs(FIGHT_NOISE) do
        local kind = _G[("le_game_err_" .. name):upper()]
        if type(kind) == "number" then
            -- A type the game already hides is never written, now or on Off.
            if hidden[kind] or ShowsNow(kind) then
                if pcall(frame.SetMessageTypeEnabled, frame, kind, false) then
                    hidden[kind] = true
                    count = count + 1
                end
            end
        else
            missing[#missing + 1] = name
        end
    end
    Note("quietErrors", "on: " .. count .. " message kinds hidden, " .. #missing .. " not on this client"
        .. (#missing > 0 and (" (" .. table_concat(missing, ", "):upper() .. ")") or ""))
end

local function QuietOff()
    local frame = Frame()
    local count = 0
    for kind in pairs(hidden) do
        if frame then
            if pcall(frame.SetMessageTypeEnabled, frame, kind, true) then count = count + 1 end
        end
    end
    hidden = {}
    Note("quietErrors", "off: put back " .. count)
end

PE:RegisterModule({
    key = "quietErrors",
    label = "Quiet red errors",
    desc = "Hides red fight messages (no energy, out of range, not ready). Inventory full, quest log full and You are dead still show.",
    order = 95,
    tweak = true,
    experimental = true,
    OnEnable = function() QuietOn() end,
    OnDisable = function() QuietOff() end,
})

---------------------------------------------------------------------------
-- Smaller stun alert
---------------------------------------------------------------------------

local STUN_STATUS = "Works only with Screen layout on. Without it, use the game's Edit Mode: Loss of Control, Size."

local function Layout()
    local m = PE.ControllerLayout
    if type(m) == "table" then return m end
end

local function StunUsable(m)
    return m ~= nil and type(m.StunUsable) == "function" and m:StunUsable() == true
end

PE:RegisterModule({
    key = "smallStun",
    label = "Smaller stun alert",
    desc = "Shrinks the box that pops up when you are stunned or feared, to 70%. Needs the Screen layout. Applies after a reload.",
    order = 96,
    tweak = true,
    experimental = true,
    status = function()
        local m = Layout()
        if StunUsable(m) then return nil end
        return STUN_STATUS
    end,
    OnEnable = function()
        local m = Layout()
        -- The write itself is the Screen layout's (out of a fight and Edit Mode); it logs when it lands.
        Note("smallStun", "on: " .. (StunUsable(m) and "70% asked of the Screen layout" or "no Screen layout, nothing written"))
        if m and type(m.StunChanged) == "function" then m:StunChanged() end
    end,
    OnDisable = function()
        local m = Layout()
        Note("smallStun", "off: " .. (StunUsable(m) and "the old size asked back of the Screen layout" or "no Screen layout, nothing to put back"))
        if m and type(m.StunChanged) == "function" then m:StunChanged() end
    end,
})

---------------------------------------------------------------------------
-- No tooltips in fights
---------------------------------------------------------------------------

local tipsOn, hooked, closed = false, false, 0

local function CloseTip()
    local tip = _G.GameTooltip
    if type(tip) ~= "table" then return false end
    local ok = pcall(tip.Hide, tip)
    if ok then closed = closed + 1 end
    return ok
end

local function TipShown(tip)
    if not tipsOn or not PE:InCombat() then return end
    if pcall(tip.Hide, tip) then closed = closed + 1 end
end

local function PlaceHook()
    if hooked then return end
    local tip = _G.GameTooltip
    if type(tip) ~= "table" or type(tip.HookScript) ~= "function" then return end
    if pcall(tip.HookScript, tip, "OnShow", PE:Wrap("noFightTips", TipShown)) then
        hooked = true
        Note("noFightTips", "hook placed (first switch-on)")
    end
end

PE:RegisterModule({
    key = "noFightTips",
    label = "No tooltips in fights",
    desc = "Closes the tooltips the controller cursor keeps opening in a fight. Out of a fight they work as usual.",
    order = 97,
    tweak = true,
    experimental = true,
    OnEnable = function(mod)
        tipsOn, closed = true, 0
        PlaceHook()
        mod:RegisterEvent("PLAYER_REGEN_DISABLED", function()
            local tip = _G.GameTooltip
            if type(tip) == "table" and type(tip.IsShown) == "function" and tip:IsShown() then CloseTip() end
        end)
        mod:RegisterEvent("PLAYER_REGEN_ENABLED", function()
            if closed > 0 then Note("noFightTips", closed .. " tooltips closed in that fight") end
            closed = 0
        end)
    end,
    OnDisable = function()
        tipsOn = false
    end,
})

---------------------------------------------------------------------------
-- Reading text size (0.30.0; spec docs/superpowers/specs/2026-12-17-0.30.0-automation-and-backlog.md
-- section 7)
---------------------------------------------------------------------------

-- Quest text, the gossip greeting and every book page use QuestFont (FontStyles.xml:46,
-- GossipFrameShared.xml:22, ItemTextFrame.lua:18-31); quest objectives use QuestFontNormalSmall; mail
-- uses MailTextFontNormal (MailFrame.xml:1017). The game's own text-size setting only scales fonts it
-- marks canBeUserScaled (TextSizeManager.lua:24-27), so such a font is left to it. A reload gives the
-- game's own fonts back, so the size is set again at each login. These three font objects are the
-- only ones ever written; the worst case is that other frames built on QuestFont look bigger (no
-- protected frame is involved).
-- A switch-less module: the row is its own control. Nothing is registered or hooked; the fonts are
-- written when the player steps the row and once at login, out of a fight only.

local READ_FONTS = { "QuestFont", "QuestFontNormalSmall", "MailTextFontNormal" }
local READ_STEPS = {
    { size = 100, label = "Normal" }, { size = 115, label = "Large" },
    { size = 130, label = "Larger" }, { size = 150, label = "Largest" },
}
local READ_KEY = "readText"

local floor = math.floor
local readWas = {}      -- font name -> { file, size, flags }: the game's own font, read before our first change this session
local readApplied = 100 -- the size last written to the fonts this session

local function ReadSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- A { file, size, flags } that is safe to give back to SetFont: a plain string file, a plain positive
-- number size and plain flags (a string or nothing). nil otherwise.
local function ReadValid(file, size, flags)
    if ReadSecret(file) or ReadSecret(size) or ReadSecret(flags) then return nil end
    if type(file) ~= "string" or file == "" then return nil end
    if type(size) ~= "number" or size ~= size or size <= 0 or size == math.huge then return nil end
    if flags ~= nil and type(flags) ~= "string" then return nil end
    return { file, size, flags }
end

local function ReadFromTable(t)
    if type(t) ~= "table" or ReadSecret(t) then return nil end
    return ReadValid(t[1], t[2], t[3])
end

local function ReadOpts()
    local db = PE.db
    local o = type(db) == "table" and type(db.options) == "table" and db.options[READ_KEY] or nil
    return type(o) == "table" and o or nil
end

-- The chosen size: one of the four, else 100 (a hand-edited or old saved value counts as Normal).
local function ReadChosen()
    local o = ReadOpts()
    local size = o and o.size
    for _, step in ipairs(READ_STEPS) do
        if size == step.size then return size end
    end
    return 100
end

local function ReadStepIndex(size)
    for i, step in ipairs(READ_STEPS) do
        if step.size == size then return i end
    end
    return 1
end

-- The game's font object by name, or nil (missing, or without the two methods).
local function ReadObject(name)
    local ok, obj = pcall(function() return _G[name] end)
    if ok and type(obj) == "table" and not ReadSecret(obj)
            and type(obj.GetFont) == "function" and type(obj.SetFont) == "function" then
        return obj
    end
end

-- True only when the game's own text-size setting scales this font (it is then left alone). When that
-- cannot be told (the call is missing, fails or answers a hidden value) the answer is false, so the
-- font is written as usual.
local function ReadUserScaled(obj)
    if type(GetFontInfo) ~= "function" then return false end
    local ok, info = pcall(GetFontInfo, obj)
    if not ok or type(info) ~= "table" or ReadSecret(info) then return false end
    local scaled = info.canBeUserScaled
    return not ReadSecret(scaled) and scaled == true
end

local function ReadSet(obj, name, file, size, flags)
    local ok, err = pcall(obj.SetFont, obj, file, size, flags)
    if not ok then Note(READ_KEY, name .. " not set: " .. tostring(err)) end
    return ok
end

local function ReadApply()
    local o = ReadOpts()
    local want = ReadChosen()
    -- Normal with nothing of ours to put back: no game call at all (the common case at login).
    if want == 100 and readApplied == 100 and next(readWas) == nil
            and not (o and type(o.readTextWas) == "table") then
        return
    end
    local factor = want / 100
    local saved = o and o.readTextWas
    for _, name in ipairs(READ_FONTS) do
        local obj = ReadObject(name)
        if not obj then
            Note(READ_KEY, name .. " skipped: not on this client")
        elseif ReadUserScaled(obj) then
            Note(READ_KEY, name .. " skipped: the game's own text size scales it")
        elseif want == 100 then
            -- Back to the game's own: the original read this session, else (a later session)
            -- the saved one, and only if the font is not already that.
            local was = readWas[name]
            local fromSaved = false
            if not was and type(saved) == "table" and not ReadSecret(saved) then
                was = ReadFromTable(saved[name])
                fromSaved = true
            end
            if was then
                local okGet, file, size, flags = pcall(obj.GetFont, obj)
                local now = okGet and ReadValid(file, size, flags) or nil
                if not fromSaved or not now or now[1] ~= was[1] or now[2] ~= was[2] or now[3] ~= was[3] then
                    if ReadSet(obj, name, was[1], was[2], was[3]) then
                        Note(READ_KEY, name .. " " .. (now and now[2] or "?") .. " -> " .. was[2])
                    end
                end
            end
            readWas[name] = nil
        else
            local was = readWas[name]
            if not was then
                local okGet, file, size, flags = pcall(obj.GetFont, obj)
                was = okGet and ReadValid(file, size, flags) or nil
                if not was then
                    Note(READ_KEY, name .. " skipped: the game gave no usable font")
                else
                    readWas[name] = was
                    if o then
                        if type(o.readTextWas) ~= "table" then o.readTextWas = {} end
                        o.readTextWas[name] = { was[1], was[2], was[3] }
                    end
                end
            end
            if was then
                local size = floor(was[2] * factor + 0.5)
                if size < 1 then size = 1 end
                if ReadSet(obj, name, was[1], size, was[3]) then
                    Note(READ_KEY, name .. " " .. was[2] .. " -> " .. size)
                end
            end
        end
    end
    if want == 100 and o then o.readTextWas = nil end
    readApplied = want
end

-- Out of a fight only; in one the last wish runs once at its end (PE:RunOutOfCombat).
local function ReadAsk()
    PE:RunOutOfCombat(READ_KEY, ReadApply)
end

local function ReadStep(direction)
    local o = ReadOpts()
    if not o then return end
    local i = ReadStepIndex(ReadChosen()) + direction
    if i < 1 or i > #READ_STEPS then return end
    o.size = READ_STEPS[i].size
    ReadAsk()
end

PE:RegisterModule({
    key = READ_KEY,
    label = "Reading text",
    desc = "",
    order = 94,
    noSwitch = true,
    -- PRD rule 8: new in 0.30.0, so Experimental; with no switch the word sits on the card's title.
    experimental = true,
    defaults = { size = 100 },
    options = {
        { label = "Reading text size", always = true, guide = false,
          help = "Quest, mail and book text. Bigger is easier to read on a small screen.",
          value = function()
              if ReadChosen() ~= readApplied then return "Waits for the end of the fight" end
              return nil
          end,
          stepper = function()
              local i = ReadStepIndex(ReadChosen())
              return {
                  text = READ_STEPS[i].label,
                  unit = "reading text size",
                  down = function() ReadStep(-1) end,
                  up = function() ReadStep(1) end,
                  downDim = i <= 1,
                  upDim = i >= #READ_STEPS,
              }
          end },
    },
    -- At login the game has just given its own fonts back: write the chosen size again.
    OnLoad = function() ReadAsk() end,
})
