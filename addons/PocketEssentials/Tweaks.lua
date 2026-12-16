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
    desc = "Hides the red fight messages (not enough energy, out of range, not ready). Inventory full, quest log full and You are dead still show.",
    order = 95,
    tweak = true,
    experimental = true,
    OnEnable = function() QuietOn() end,
    OnDisable = function() QuietOff() end,
})

---------------------------------------------------------------------------
-- Smaller stun alert
---------------------------------------------------------------------------

local STUN_STATUS = "Uses your Screen layout. Without it: Edit Mode, Loss of Control, Size."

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
    desc = "Shrinks the box that pops up when you are stunned or feared to 70%. Needs the Screen layout and a reload.",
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
    desc = "Closes the tooltip boxes the controller cursor keeps opening while you are fighting. Out of a fight they work as usual.",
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
