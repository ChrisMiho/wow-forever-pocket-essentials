-- The 0.32.0 stand-ins in tests/lib/fakeclient.lua behave as Blizzard's forever source says
-- (the spec, docs/superpowers/specs/2026-12-28-0.32.0-healer-taps-and-dispel.md, cites each
-- file). The modules that use them have their own tests; these keep the stand-ins themselves
-- honest.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local function new(setup)
    local c = T.new({ setup = setup })
    return c, c.env
end

local function unitButton(env, unit)
    local b = env.CreateFrame("Button", nil, env.UIParent, "SecureUnitButtonTemplate")
    b:SetAttribute("unit", unit)
    b:SetAttribute("*type1", "target")
    b:RegisterForClicks("LeftButtonUp")
    b:SetPoint("BOTTOMLEFT", env.UIParent, "BOTTOMLEFT", 10, 10)
    b:SetSize(40, 40)
    return b
end

local function blockedNames(c)
    local out = {}
    for i, b in ipairs(c.blocked) do out[i] = b.name end
    return out
end

test("0.32.0 stand-ins: a unit button is protected, keeps its attributes, and a click targets its unit", function()
    local c, env = new(function(cl) cl.world.units.party2 = { name = "Bo" } end)
    local b = unitButton(env, "party2")
    eq({ b:IsProtected() }, { true, true })
    eq(b:GetAttribute("unit"), "party2")
    eq(b:GetAttribute("*type1"), "target")
    eq({ env.UIParent:IsProtected() }, { false, false }, "UIParent is left out of the stand-in's rule")
    local taps = 0
    b:SetScript("PostClick", function(_, button, down) taps = taps + 1 eq({ button, down }, { "LeftButton", false }) end)
    c:click(b)
    eq(#c:callsTo("TargetUnit"), 1)
    eq(c:callsTo("TargetUnit")[1].args[1], "party2")
    eq(taps, 1, "PostClick runs after the game's click")
    -- A unit that is not there: the click does nothing (SecureTemplates.lua:719); PostClick still runs.
    c.world.units.party2 = nil
    c:click(b)
    eq(#c:callsTo("TargetUnit"), 1)
    eq(taps, 2)
    -- No action for the button, or a click the button does not take: nothing.
    c.world.units.party2 = { name = "Bo" }
    c:click(b, "RightButton")
    eq(#c:callsTo("TargetUnit"), 1, "a right click is not registered")
    eq(taps, 2)
    b:SetAttribute("*type1", nil)
    c:click(b)
    eq(#c:callsTo("TargetUnit"), 1, "no type, no action")
    -- A plain button has no attribute setter trouble and is not protected.
    local plain = env.CreateFrame("Button", nil, env.UIParent)
    eq({ plain:IsProtected() }, { false, false })
    -- A client without the template refuses it.
    local none = T.new({ setup = function(cl) cl.world.noSecureTemplate = true end })
    check(not pcall(none.env.CreateFrame, "Button", nil, none.env.UIParent, "SecureUnitButtonTemplate"),
        "the template was made on a client without it")
    check(not pcall(env.CreateFrame, "Button", nil, env.UIParent, "SomeOtherTemplate"), "an unknown template was made")
    c:assertClean()
end)

test("0.32.0 stand-ins: every protected call on a unit button in a fight is refused and kept", function()
    local c, env = new(function(cl) cl.world.units.party1 = { name = "Ana" } end)
    local b = unitButton(env, "party1")
    local level = b:GetFrameLevel()
    c:enterCombat()
    -- The negative control: a Hide by addon code in a fight lands in c.blocked and does nothing.
    b:Hide()
    eq(blockedNames(c), { "Button:Hide" })
    eq(b:IsShown(), true, "the refused Hide hid it")
    b:Show()
    b:SetShown(false)
    b:SetPoint("BOTTOMLEFT", env.UIParent, "BOTTOMLEFT", 99, 99)
    b:ClearAllPoints()
    b:SetAllPoints(env.UIParent)
    b:SetSize(1, 1)
    b:SetWidth(2)
    b:SetHeight(3)
    b:SetScale(2)
    b:SetFrameLevel(level + 50)
    b:SetFrameStrata("HIGH")
    b:EnableMouse(false)
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("unit", "party4")
    env.RegisterUnitWatch(b)
    env.UnregisterUnitWatch(b)
    eq(blockedNames(c), { "Button:Hide", "Button:Show", "Button:SetShown", "Button:SetPoint", "Button:ClearAllPoints",
        "Button:SetAllPoints", "Button:SetSize", "Button:SetWidth", "Button:SetHeight", "Button:SetScale",
        "Button:SetFrameLevel", "Button:SetFrameStrata", "Button:EnableMouse", "Button:RegisterForClicks",
        "Button:SetAttribute", "RegisterUnitWatch", "UnregisterUnitWatch" })
    -- Nothing changed.
    eq({ b:GetWidth(), b:GetHeight() }, { 40, 40 })
    eq(b:GetFrameLevel(), level)
    eq(b:GetAttribute("unit"), "party1")
    eq({ c._rect(b) }, { 10, 50, 50, 10 })
    -- Not protected: SetAlpha, SetScript, HookScript; and reading.
    local n = #c.blocked
    b:SetAlpha(0.5)
    b:SetScript("PostClick", function() end)
    b:HookScript("OnShow", function() end)
    eq(b:IsShown(), true)
    eq(#c.blocked, n)
    -- A plain frame in a fight is not refused.
    local plain = env.CreateFrame("Frame", nil, env.UIParent)
    plain:Hide()
    plain:SetSize(5, 5)
    eq(#c.blocked, n)
    -- After the fight the same calls go through.
    c:leaveCombat()
    b:Hide()
    b:SetSize(20, 20)
    eq(#c.blocked, n)
    eq({ b:IsShown(), b:GetWidth() }, { false, 20 })
    check(#c:problems() == n, "problems are the refusals only")
end)

test("0.32.0 stand-ins: a frame that carries a unit button, or that one is anchored to, counts as protected", function()
    local c, env = new()
    local carrier = env.CreateFrame("Frame", nil, env.UIParent)
    local above = env.CreateFrame("Frame", nil, env.UIParent)
    local target = env.CreateFrame("Frame", nil, env.UIParent)
    local beside = env.CreateFrame("Frame", nil, env.UIParent)
    carrier:SetAllPoints(above) -- anchored to `above`, not its child: `above` stays plain
    local b = env.CreateFrame("Button", nil, carrier, "SecureUnitButtonTemplate")
    b:SetPoint("CENTER", target, "CENTER", 0, 0)
    eq({ carrier:IsProtected() }, { true, false }, "the parent")
    eq({ target:IsProtected() }, { true, false }, "the anchor target")
    eq({ beside:IsProtected() }, { false, false })
    eq({ above:IsProtected() }, { true, false }, "what a protected frame is anchored to")
    -- A child of the button is plain, and a frame anchored to the button is plain.
    local child = env.CreateFrame("Frame", nil, b)
    local hanger = env.CreateFrame("Frame", nil, env.UIParent)
    hanger:SetPoint("TOP", b, "BOTTOM", 0, 0)
    eq({ child:IsProtected() }, { false, false })
    eq({ hanger:IsProtected() }, { false, false })
    c:enterCombat()
    carrier:Hide()
    target:SetPoint("CENTER", env.UIParent, "CENTER", 0, 0)
    beside:Hide()
    child:Hide()
    eq(blockedNames(c), { "Frame:Hide", "Frame:SetPoint" })
    eq(carrier:IsShown(), true)
end)

test("0.32.0 stand-ins: the unit watch shows and hides a button with its unit, in a fight too, and that is no refusal", function()
    local c, env = new(function(cl) cl.world.units.party1 = { name = "Ana" } end)
    local one, two = unitButton(env, "party1"), unitButton(env, "party2")
    local seen = {}
    two:HookScript("OnShow", function() seen[#seen + 1] = "shown" end)
    two:HookScript("OnHide", function() seen[#seen + 1] = "hidden" end)
    env.RegisterUnitWatch(one)
    env.RegisterUnitWatch(two)
    -- Registering updates at once (SecureStateDriver.lua:171-175).
    eq({ one:IsShown(), two:IsShown() }, { true, false })
    eq(seen, { "hidden" })
    eq(two:GetAttribute("statehidden"), true)
    c:enterCombat()
    c.world.units.party2 = { name = "Bo" }
    c:fire("GROUP_ROSTER_UPDATE")
    eq(two:IsShown(), true, "shown by the game in a fight")
    eq(two:GetAttribute("statehidden"), nil)
    c.world.units.party1 = nil
    c:advance(0.3) -- the manager's own tick, every 0.2 s
    eq(one:IsShown(), false, "hidden by the game's tick in a fight")
    eq(seen, { "hidden", "shown" })
    eq(#c.blocked, 0, "the game's own show and hide are not refusals")
    c:leaveCombat()
    env.UnregisterUnitWatch(two)
    c.world.units.party2 = nil
    c:fire("GROUP_ROSTER_UPDATE")
    eq(two:IsShown(), true, "no longer watched")
    c:assertClean()
end)

test("0.32.0 stand-ins: the aura button takes dispel type textures under it, and the game draws them", function()
    local c, env = new(function(cl)
        cl.world.auraContainer = true
        cl.world.units.party1 = { name = "Ana", auras = {
            { name = "Bleed", dispelName = "Bleed" },                      -- nothing this character can remove
            { name = "Hex", dispelName = "Curse", canDispel = true },
            { name = "Blessing", helpful = true },
        } }
    end)
    local styles = env.Enum.CustomAuraButtonDispelTypeTextureStyle
    eq({ styles.Icon, styles.PreserveAsset }, { 2, 3 })
    local box = env.CreateFrame("AuraContainer", nil, env.UIParent, "CustomAuraContainerTemplate")
    box:SetUnit("party1")
    local edge, sign
    box:AddAuraGroup("g", "HARMFUL|RAID", { maxFrameCount = 1, initializeFrame = function(button)
        if edge then return end
        edge, sign = button:CreateTexture(nil, "OVERLAY"), button:CreateTexture(nil, "OVERLAY")
        edge:SetColorTexture(1, 1, 1, 1)
        button:AddDispelTypeTexture(edge, { style = styles.PreserveAsset })
        button:AddDispelTypeTexture(sign, { style = styles.Icon })
    end })
    local button = box:GetAuraGroupFrame("g", 1)
    local kept = c._state(button).aura.dispel
    eq(#kept, 2)
    eq({ kept[1].texture, kept[1].options.style, kept[2].texture, kept[2].options.style }, { edge, 3, sign, 2 })
    -- The region rule, the type rule and the style rule (AuraContainerUtil.lua:311-341).
    check(not pcall(button.AddDispelTypeTexture, button, env.UIParent:CreateTexture(), {}), "a texture outside the button was accepted")
    check(not pcall(button.AddDispelTypeTexture, button, button:CreateFontString(), {}), "a font string was accepted")
    check(not pcall(button.AddDispelTypeTexture, button, button:CreateTexture(), { style = 99 }), "an unknown style was accepted")
    -- What the game draws (CustomAuraButton.lua:519-560, :694-705): the first aura that passes the filter.
    c:drawAuraGroup(box, "g")
    eq(button:IsShown(), true)
    eq({ edge:IsShown(), sign:IsShown() }, { true, true })
    eq(c._state(sign).atlas, "RaidFrame-Icon-DebuffCurse")
    eq(c._state(edge).vertexColor, { 0.6, 0.0, 1.0, 1 })
    eq(c._state(edge).color, { 1, 1, 1, 1 }, "the asset is kept")
    -- Dispelled: the button and its textures hide.
    table.remove(c.world.units.party1.auras, 2)
    c:drawAuraGroup(box, "g")
    eq({ button:IsShown(), edge:IsShown(), sign:IsShown() }, { false, false, false })
    c:assertClean()
end)

test("0.32.0 stand-ins: aura data has the dispel fields, RAID filters, and a read can raise in a fight", function()
    local c, env = new(function(cl)
        cl.world.units.party1 = { name = "Ana", auras = {
            { name = "Wound" },
            { name = "Venom", dispelName = "Poison", canDispel = true },
            { name = "Rot", dispelName = "Disease", canDispel = true },
            { name = "Might", helpful = true },
        } }
    end)
    local get = env.C_UnitAuras.GetAuraDataByIndex
    local all = get("party1", 1, "HARMFUL")
    eq({ all.dispelName, all.canActivePlayerDispel }, { nil, false })
    local first, second = get("party1", 1, "HARMFUL|RAID"), get("party1", 2, "HARMFUL|RAID")
    eq({ first.dispelName, first.canActivePlayerDispel }, { "Poison", true })
    eq(second.dispelName, "Disease")
    eq(get("party1", 3, "HARMFUL|RAID"), nil)
    -- Hidden fields in a restricted fight, as the others.
    c.world.auraSecret = true
    local hidden = get("party1", 1, "HARMFUL|RAID")
    check(env.issecretvalue(hidden.dispelName), "the dispel name is plain with auras restricted")
    c.world.auraSecret = false
    -- The mode: in a fight the read raises (what the game does for tainted code).
    c.world.auraFightRaises = true
    eq(get("party1", 1, "HARMFUL|RAID").dispelName, "Poison", "out of a fight it answers")
    c:enterCombat()
    local ok, err = pcall(get, "party1", 1, "HARMFUL|RAID")
    eq(ok, false)
    check(tostring(err):find("Auras cannot be accessed when secret", 1, true), "the game's words: " .. tostring(err))
    c:leaveCombat()
    -- The colours and the four pictures' names.
    local colour = env.AuraUtil.GetAuraBorderColor("Magic")
    eq({ colour:GetRGBA() }, { 0.2, 0.6, 1.0, 1 })
    eq({ env.AuraUtil.GetAuraBorderColor("Poison"):GetRGB() }, { 0.0, 0.6, 0.0 })
    eq({ env.AuraUtil.GetAuraBorderColor(nil):GetRGB() }, { 0.8, 0.0, 0.0 }, "no kind: the plain debuff red")
    c:assertClean()
end)
