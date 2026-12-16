-- The 0.28.0 stand-ins in tests/lib/fakeclient.lua behave as Blizzard's forever source says
-- (the spec, docs/superpowers/specs/2026-12-15-0.28.0-qol.md, cites each file). The modules that
-- use them have their own tests; these keep the stand-ins themselves honest.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local function new(setup)
    local c = T.new({ setup = setup })
    return c, c.env
end

test("0.28.0 stand-ins: the aura container records the calls a module makes", function()
    local c, env = new(function(cl) cl.world.auraContainer = true end)
    local box = env.CreateFrame("AuraContainer", nil, env.UIParent, "CustomAuraContainerTemplate")
    box:SetUnit("target")
    local made = 0
    box:AddAuraGroup("g", env.AuraUtil.CreateFilterString("HARMFUL", "PLAYER"), { maxFrameCount = 6,
        initializeFrame = function() made = made + 1 end })
    check(box:HasAuraGroup("g"), "group not added")
    eq(made, 10, "AddAuraGroup makes one batch of 10 (Blizzard_AuraContainerShared.lua:105)")
    c:fillAuraGroup(box, "g")
    eq(made, 20)
    eq(box:GetAuraGroupFrameCount("g"), 20)
    check(not pcall(box.AddAuraGroup, box, "h", "HARMFUL", { sortMethod = 99 }), "an unknown sort method was accepted")
    eq(env.AuraContainerSortMethod.Default, 0)
    local button = box:GetAuraGroupFrame("g", 1)
    local mine = button:CreateTexture()
    button:SetIcon(mine)
    eq(c._state(button).aura.icon, mine)
    check(not pcall(button.SetIcon, button, env.UIParent:CreateTexture()), "a texture outside the button was accepted")
    box:SetAuraGroupMaxFrameCount("g", 3)
    box:UpdateAllAuras()
    check(not pcall(box.AddAuraGroup, box, "g", "HARMFUL", {}), "a second group with the same key was accepted")
    local names = {}
    for _, call in ipairs(c.calls) do names[call.name] = (names[call.name] or 0) + 1 end
    eq(names["AuraContainer:SetUnit"], 1)
    eq(names["AuraContainer:UpdateAllAuras"], 1)
    local plain = T.new({})
    check(not pcall(plain.env.CreateFrame, "AuraContainer", nil, plain.env.UIParent, "CustomAuraContainerTemplate"),
        "the plain client made an aura container")
end)

test("0.28.0 stand-ins: nameplates, quest mobs, chat sending, sounds, errors", function()
    local c, env = new()
    local plate = c:addNameplate("nameplate1")
    eq(env.C_NamePlate.GetNamePlateForUnit("nameplate1"), plate)
    eq(#env.C_NamePlate.GetNamePlates(), 1)
    check(plate.UnitFrame.healthBar ~= nil, "no health bar")
    plate.UnitFrame:SetAlphaFromBoolean(true, 1, 0)
    c.world.questMobs.nameplate1 = true
    eq(env.C_QuestLog.UnitIsRelatedToActiveQuest("nameplate1"), true)
    c:removeNameplate("nameplate1")
    eq(#env.C_NamePlate.GetNamePlates(), 0)

    env.C_ChatInfo.SendChatMessage("hello", "PARTY")
    eq(c.sent[1], { text = "hello", chatType = "PARTY" })
    c.world.instanceGroup, c.world.group = true, "party"
    eq({ env.IsInGroup(env.LE_PARTY_CATEGORY_INSTANCE), env.IsInRaid(env.LE_PARTY_CATEGORY_INSTANCE) }, { true, false })
    env.PlaySound(env.SOUNDKIT.READY_CHECK, "Master")
    eq(c.calls[#c.calls].args[1], 8960)

    local seen = 0
    env.UIErrorsFrame:HookScript("OnEvent", function() seen = seen + 1 end)
    c:uiError(1, "Out of range")
    eq(seen, 1)
    eq(#c.errorsShown, 1)
    env.UIErrorsFrame:SetMessageTypeEnabled(1, false)
    c:uiError(1, "Out of range")
    eq(#c.errorsShown, 1)

    c.world.xp = { cur = 100, max = 1000 }
    c.world.rewardXP[55] = 250
    eq({ env.UnitXP("player"), env.UnitXPMax("player"), env.GetQuestLogRewardXP(55) }, { 100, 1000, 250 })
    eq(env.UnitInRange("party1"), true)
    local curve = env.C_CurveUtil.CreateColorCurve()
    curve:AddPoint(0, "red")
    curve:AddPoint(1, "green")
    eq(curve:Evaluate(1), "green")
end)
