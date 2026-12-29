local ADDON_NAME, PE = ...

-- Ammo and shard count (0.33.0, option ammoCount "Ammo and shard count"; spec
-- docs/superpowers/specs/2026-12-29-0.33.0-count-and-combo-max.md, §1): one small box under the
-- left end of your bar: the item's own picture, a divider, the number. For a class the game says
-- uses ammo it is the equipped ammo; for a warlock the soul shards; for every other class nothing
-- is made. Low (ammo under 200, no shard left) turns the edge, the divider and the number red;
-- with no shard left the picture also dims.
--
--   PE.SlimCount.Start()   called by SlimBars.lua at the end of its start.
--   PE.SlimCount.Stop()    called by SlimBars.lua when the bars stop: the events dropped, the box
--                          hidden.
--   PE.SlimCount.Sync()    called by the option's row: the box is made (once), shown and follows
--                          the game's events, or drops them and hides, as the option, the bars
--                          and the class ask.
--   PE.SlimCount.Status()  want (the option On and the bars run), kind ("ammo", "shards" or
--                          nil), shown.
--
-- It is part of Controller layout (error key "ctrlLayout"; debug lines under the same key, each
-- starting "count:") and runs only while Slim bars run. With the option Off, or for a class with
-- no count, no frame is made and no event is held. No timer and no OnUpdate anywhere.
--
-- To look at only: a plain frame of ours, a child of your bar's own frame (SlimBars.lua), so it
-- moves and hides with it and takes no mouse. It is not protected: shown, hidden and written in
-- a fight too. Its spot and sizes are Plan.B25.count (ControllerLayout.lua; "count" in
-- Plan.SlimRects); its width follows the number (Plan.CountWidth).
--
-- A value the game hides is tested first (issecretvalue) and never compared, added or joined
-- here: a hidden number shows "?" in white and is said once.
--
-- Where the facts come from (paths under Interface/AddOns/ of the forever branch, build
-- 1.60.1.71091; DOC/ = Blizzard_APIDocumentationGenerated/):
--   * UnitUsesAmmo("player") (DOC/UnitDocumentation.lua:3359): the game's own character window
--     shows its ammo slot by it (Blizzard_UIPanels_Game/Camelot/PaperDollFrame.lua:1517).
--   * C_PaperDollInfo.GetInventorySlotInfo("AmmoSlot") (DOC/PaperDollInfoDocumentation.lua:164;
--     may give nothing): the slot's number, as PaperDollFrame.lua:1953-1958 reads it.
--   * GetInventoryItemTexture("player", slot) and GetInventoryItemCount("player", slot): as
--     PaperDollFrame.lua:2178 and 2185 read them for the slot's button. No picture means nothing
--     is equipped there (:2180); the count is not asked then.
--   * C_Item.GetItemCount(item) (DOC/ItemDocumentation.lua:451) and C_Item.GetItemIconByID(item)
--     (:611, the picture may be nothing).
--   * UnitClassBase("player"): as SlimMarks.lua reads it.
--   * Events: UNIT_INVENTORY_CHANGED (DOC/UnitDocumentation.lua:4343, held for "player" only),
--     BAG_UPDATE_DELAYED (DOC/ContainerDocumentation.lua:677), PLAYER_ENTERING_WORLD.
-- Not proven off the device (docs/ARCHITECTURE.md, Unverified API): that the soul shard is still
-- item 6265 on this client, that UnitUsesAmmo is true for a hunter, and that one of the three
-- events comes each time the number changes.

local type, pcall, tostring = type, pcall, tostring

local Count = {}
PE.SlimCount = Count

local KEY = "ctrlLayout"   -- the error key and the debug lines' key: part of Controller layout
local OPTION = "ammoCount"
local SHARD = 6265         -- the soul shard's item number (unverified on this client)
local LOW_AMMO = 200       -- ammo under this is low; shards are low at 0
local DIM = 0.55           -- the picture with no shard left
local GROUND_ALPHA = 0.6   -- the dark see-through ground, as the slim bars'
local BLACK = { 0, 0, 0 }
local WHITE = { 1, 1, 1 }
local RED = { 1.00, 0.25, 0.25 }
local HIDDEN = "?"

local started = false  -- between Start and Stop: the slim bars run
local active = false   -- the box follows the game's events
local kind             -- "ammo", "shards", or false: this class has no count (read once a session)
local slot             -- the ammo slot's number, once read
local box              -- { frame, icon, divider, text, edges, listener } once made
local shown = false
local last = {}        -- what the box shows now: text, low, icon, dim, w
local state            -- the last state said: "shown for ammo", "hidden", ...
local lowSaid = false  -- "count: low" is said when the count turns low, not at each read
local logged = {}      -- [text] = true: said once this session

-- Read only, for the offline tests and for looking around in /dump.
Count.view = { last = last }

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- True for a plain nil (a hidden value is never compared, not even with nil).
local function Nothing(v)
    return not IsSecret(v) and v == nil
end

local function Note(text)
    if PE.debugOn then PE:Debug(KEY, "count: " .. text) end
end

local function Once(text)
    if logged[text] then return end
    logged[text] = true
    Note(text)
end

-- One of the game's functions: true and its answers, or false (said once: missing, or what it raised).
local function Call(what, fn, ...)
    if type(fn) ~= "function" then
        Once(what .. " is missing on this client")
        return false
    end
    local ok, a, b = pcall(fn, ...)
    if not ok then
        Once(what .. " failed: " .. tostring(a))
        return false
    end
    return true, a, b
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

-- What this character counts, read once a session and only with the option On: a warlock the
-- soul shards, a class the game says uses ammo the ammo, any other class nothing.
local function Kind()
    if kind ~= nil then return kind end
    local okClass, class = Call("UnitClassBase", UnitClassBase, "player")
    if okClass and not IsSecret(class) and class == "WARLOCK" then
        kind = "shards"
        return kind
    end
    local okAmmo, uses = Call("UnitUsesAmmo", UnitUsesAmmo, "player")
    if okAmmo and not IsSecret(uses) and uses == true then
        kind = "ammo"
        return kind
    end
    kind = false
    Note("not for this class")
    return kind
end

---------------------------------------------------------------------------
-- The box (made once)
---------------------------------------------------------------------------

local function Make(parent)
    local plan = PE.LayoutPlan
    local C = plan.B25.count
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(plan.CountWidth(1), C.h)
    f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, -C.gap)
    f:Hide()
    local ground = f:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints(f)
    ground:SetColorTexture(0, 0, 0, GROUND_ALPHA)
    -- The edge, 1 wide: top, bottom, left, right.
    local edges = {}
    for i, e in ipairs({ { "TOPLEFT", "TOPRIGHT", false }, { "BOTTOMLEFT", "BOTTOMRIGHT", false },
        { "TOPLEFT", "BOTTOMLEFT", true }, { "TOPRIGHT", "BOTTOMRIGHT", true } }) do
        local line = f:CreateTexture(nil, "BORDER")
        line:SetColorTexture(BLACK[1], BLACK[2], BLACK[3], 1)
        line:SetPoint(e[1], f, e[1], 0, 0)
        line:SetPoint(e[2], f, e[2], 0, 0)
        if e[3] then line:SetWidth(1) else line:SetHeight(1) end
        edges[i] = line
    end
    -- The picture: a square inside the edge, at the left.
    local side = C.h - 2
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(side, side)
    icon:SetPoint("LEFT", f, "LEFT", 1, 0)
    icon:Hide()
    local divider = f:CreateTexture(nil, "BORDER")
    divider:SetColorTexture(BLACK[1], BLACK[2], BLACK[3], 1)
    divider:SetSize(1, side)
    divider:SetPoint("LEFT", f, "LEFT", 1 + side, 0)
    -- The number: the bars' own letters, from the right.
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    local sizes = type(plan.SlimText) == "function" and plan.SlimText() or nil
    pcall(text.SetFont, text, file, type(sizes) == "table" and sizes.bar or 12, "OUTLINE")
    text:SetWordWrap(false)
    text:SetPoint("RIGHT", f, "RIGHT", -1 - C.pad, 0)
    local listener = CreateFrame("Frame")
    return { frame = f, icon = icon, divider = divider, text = text, edges = edges, listener = listener }
end

-- The box written: only what changed is sent to the game. text: a plain string. low: red or not.
-- picture: what the game gave (it may be hidden), or a plain nil for none. dim: the picture's alpha.
local function Draw(text, low, picture, dim)
    if last.text ~= text then
        last.text = text
        box.text:SetText(text)
        local w = PE.LayoutPlan.CountWidth(#text)
        if last.w ~= w then
            last.w = w
            box.frame:SetWidth(w)
        end
    end
    if last.low ~= low then
        last.low = low
        local c = low and RED or BLACK
        for _, line in ipairs(box.edges) do line:SetColorTexture(c[1], c[2], c[3], 1) end
        box.divider:SetColorTexture(c[1], c[2], c[3], 1)
    end
    -- The number's colour: red when low, white otherwise (a hidden number is never low).
    local colour = low and "red" or "white"
    if last.colour ~= colour then
        last.colour = colour
        local c = low and RED or WHITE
        box.text:SetTextColor(c[1], c[2], c[3], 1)
    end
    -- The picture goes to the game as it came; a hidden one is never compared, so it is set again
    -- at each read.
    local none = Nothing(picture)
    if none then
        if last.icon ~= false then
            last.icon = false
            box.icon:Hide()
        end
    elseif IsSecret(picture) or last.icon ~= picture then
        last.icon = (not IsSecret(picture)) and picture or true
        if not pcall(box.icon.SetTexture, box.icon, picture) then Once("the picture could not be shown") end
        box.icon:Show()
    end
    if last.dim ~= dim then
        last.dim = dim
        box.icon:SetAlpha(dim)
    end
end

local function Say(text)
    if state == text then return end
    state = text
    Note(text)
end

local function ShowBox(show)
    if shown == show then return end
    shown = show
    if show then box.frame:Show() else box.frame:Hide() end
end

-- Low said when the count turns low, once for each time it does.
local function SayLow(low)
    if low and not lowSaid then Note("low") end
    lowSaid = low
end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------

-- The equipped ammo: its picture and how many. Nothing equipped: no picture, 0, red.
local function ReadAmmo()
    if not slot then
        local info = type(C_PaperDollInfo) == "table" and C_PaperDollInfo.GetInventorySlotInfo or nil
        local ok, id = Call("C_PaperDollInfo.GetInventorySlotInfo", info, "AmmoSlot")
        if not (ok and not IsSecret(id) and type(id) == "number") then
            Once("the ammo slot could not be read")
            ShowBox(false)
            Say("hidden")
            return
        end
        slot = id
    end
    local okPicture, picture = Call("GetInventoryItemTexture", GetInventoryItemTexture, "player", slot)
    if not okPicture then picture = nil end
    if Nothing(picture) then
        Draw("0", true, nil, 1)
        ShowBox(true)
        Say("shown for ammo")
        SayLow(true)
        return
    end
    local okCount, n = Call("GetInventoryItemCount", GetInventoryItemCount, "player", slot)
    local low -- nil: not known (hidden, or no number at all), so nothing is said about it
    if not okCount or IsSecret(n) or type(n) ~= "number" then
        -- Never compared; "?" in white.
        if okCount then Once(IsSecret(n) and "the number is hidden" or "no number came") end
        Draw(HIDDEN, false, picture, 1)
    else
        low = n < LOW_AMMO
        Draw(tostring(n), low, picture, 1)
    end
    ShowBox(true)
    Say("shown for ammo")
    if low ~= nil then SayLow(low) end
end

-- The soul shards in the bags. No such item on this client (no picture and none counted): said
-- once, and the box hides.
local function ReadShards()
    local known = type(C_Item) == "table"
    local okCount, n = Call("C_Item.GetItemCount", known and C_Item.GetItemCount or nil, SHARD)
    local okPicture, picture = Call("C_Item.GetItemIconByID", known and C_Item.GetItemIconByID or nil, SHARD)
    if not okPicture then picture = nil end
    local hidden = okCount and IsSecret(n)
    local plain = okCount and not hidden and type(n) == "number"
    if Nothing(picture) and not hidden and not (plain and n > 0) then
        Once("no soul shard item found")
        ShowBox(false)
        Say("hidden")
        return
    end
    local low -- nil: not known
    if not plain then
        if hidden then Once("the number is hidden") elseif okCount then Once("no number came") end
        Draw(HIDDEN, false, picture, 1)
    else
        low = n <= 0
        Draw(tostring(n), low, picture, low and DIM or 1)
    end
    ShowBox(true)
    Say("shown for shards")
    if low ~= nil then SayLow(low) end
end

local function Read()
    if not active then return end
    if kind == "ammo" then ReadAmmo() elseif kind == "shards" then ReadShards() end
end

---------------------------------------------------------------------------
-- Start, Stop, Sync
---------------------------------------------------------------------------

local function Off(why)
    if not active then return end
    active = false
    box.listener:UnregisterAllEvents()
    shown = false
    box.frame:Hide()
    state = nil
    lowSaid = false
    Note("off: " .. why)
end

local function Register()
    local l = box.listener
    local ok, err = pcall(l.RegisterUnitEvent, l, "UNIT_INVENTORY_CHANGED", "player")
    if not ok then Once("the event UNIT_INVENTORY_CHANGED could not be registered: " .. tostring(err)) end
    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD" }) do
        ok, err = pcall(l.RegisterEvent, l, event)
        if not ok then Once("the event " .. event .. " could not be registered: " .. tostring(err)) end
    end
end

local function SyncNow()
    if not (started and OptionOn()) then
        Off(started and "switched Off" or "the bars stopped")
        return
    end
    if active then return end
    if not Kind() then return end
    if not box then
        local slim = PE.SlimBars
        local view = type(slim) == "table" and slim.view or nil
        local player = type(view) == "table" and type(view.bars) == "table" and view.bars.player or nil
        local parent = type(player) == "table" and player.frame or nil
        local plan = PE.LayoutPlan
        if not parent or type(plan) ~= "table" or type(plan.B25) ~= "table" or type(plan.B25.count) ~= "table"
            or type(plan.CountWidth) ~= "function" then
            Once("not made: your bar or the plan is not there")
            return
        end
        box = Make(parent)
        Count.view.box = box
        box.listener:SetScript("OnEvent", PE:Wrap(KEY, Read))
    end
    Register()
    active = true
    Read()
end

-- The public functions are set by string key, as in SlimBars.lua ("Start" and "Stop" are also
-- names of the game's own).
Count["Start"] = function()
    started = true
    PE:Safe(KEY, SyncNow)
end

Count["Stop"] = function()
    started = false
    PE:Safe(KEY, SyncNow)
end

Count["Sync"] = function()
    PE:Safe(KEY, SyncNow)
end

Count["Status"] = function()
    return started and OptionOn(), kind or nil, shown
end
