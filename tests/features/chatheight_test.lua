-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, §2): the chat's height is a whole number of its
-- text lines. The game stacks the chat's lines up from the window's bottom and cuts the top one
-- off where the window ends, so at the built 170 the top line was cut at most text sizes. The
-- plan reads one line of the chat's font (Snap.ChatLine: out of a fight, on a hidden text of our
-- own) and Plan.ChatHeight gives the most whole lines that fit in 170.
--
-- The stand-in's line is 17/18 of the text size (fakeclient.lua, GetLineHeight): its default chat
-- text of 18 has lines 17 high, so 170 is ten whole lines and nothing changes; a test of another
-- height changes the chat text size, as a player would. What a line really measures in the game,
-- only the device can show.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

-- The helpers hang on one table (as screensize_test.lua).
local H = {}

function H.deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = H.deepCopy(x) end
    return out
end

-- A login with the Gamepad UI on, the Screen layout saved On, Slim bars On and the Debug log on.
-- o.size: the chat text size (nil: the game's 18); o.fight: the login is in a fight; o.setup(c)
-- before the addon loads.
function H.client(o)
    o = o or {}
    local file = o.saved or { options = { ctrlLayout = { slim = 1 } } }
    file.debug = file.debug or {}
    file.debug.on = true
    file.enabled = file.enabled or {}
    if file.enabled.ctrlLayout == nil then file.enabled.ctrlLayout = true end
    local c, PE = T.new({ gamepadUI = true, saved = file, savedChar = o.char, setup = function(c2)
        c2.world.layouts = o.layouts or { layouts = {}, activeLayout = 3 }
        if o.size then
            for _, f in ipairs(c2.chatWindows) do f:SetFont("Fonts\\ARIALN.TTF", o.size, "") end
        end
        if o.fight then c2.world.inCombat = true end
        if o.setup then o.setup(c2) end
    end })
    return c, PE, PE:GetModule("ctrlLayout")
end

-- The next login of the same character, with the layouts the last client left.
function H.relogin(c, o)
    o = o or {}
    return H.client({ saved = rawget(c.env, "PocketEssentialsDB"), char = rawget(c.env, "PocketEssentialsCharDB"),
        layouts = H.deepCopy(c.world.layouts), size = o.size, fight = o.fight, setup = o.setup })
end

-- A character whose layout is made, active and placed: the second login.
function H.placed(o)
    local a = H.client(o)
    local c, PE, m = H.relogin(a, o)
    c:advance(1)
    return c, PE, m
end

function H.lines(c, text)
    local all, from = rawget(c.env, "PocketEssentialsDB").debug.lines, 1
    for i, line in ipairs(all) do if line:find("---- session ---- ", 1, true) then from = i end end
    local out = {}
    for i = from, #all do
        local got = all[i]:match("^%S+ ctrlLayout: (.*)$")
        if got and got:find(text, 1, true) then out[#out + 1] = got end
    end
    return out
end

function H.layoutCalls(c)
    return #c:callsTo("C_EditMode.SaveLayouts") + #c:callsTo("C_EditMode.SetActiveLayout") + #c:callsTo("C_EditMode.OnLayoutAdded")
end

function H.reloadReason(PE)
    for _, r in ipairs(PE.reloadReasons) do
        if r.key == "ctrlLayout" then return r.reason end
    end
    return nil
end

-- The chat's height in this character's own saved layout (Edit Mode keeps hundreds and the rest).
function H.written(c)
    local E = c.env.Enum
    for _, l in ipairs(c.world.layouts.layouts) do
        if type(l.layoutName) == "string" and l.layoutName:sub(-4) == " -PE" then
            for _, e in ipairs(l.systems) do
                if e.system == E.EditModeSystem.ChatFrame then
                    local hundreds, rest
                    for _, s in ipairs(e.settings) do
                        if s.setting == E.EditModeChatFrameSetting.HeightHundreds then hundreds = s.value end
                        if s.setting == E.EditModeChatFrameSetting.HeightTensAndOnes then rest = s.value end
                    end
                    return hundreds * 100 + rest
                end
            end
        end
    end
    return nil
end

-- The stand-in's line for a chat text size, and the height the plan must give for it.
function H.line(size) return size * 17 / 18 end
function H.height(size) return math.floor(math.floor(170 / H.line(size) + 1e-6) * H.line(size) + 0.5) end

---------------------------------------------------------------------------
-- The pure function
---------------------------------------------------------------------------

test("chat height: Plan.ChatHeight is the most whole lines in 170, a whole number, and 170 with no line", function()
    local c, PE = T.new({})
    local Plan = PE.LayoutPlan
    local function at(line) Plan.chatLine = line return Plan.ChatHeight() end
    eq(at(nil), 170, "no line")
    -- line, lines that fit, height
    for _, k in ipairs({ { 17, 10, 170 }, { 8.5, 20, 170 }, { 10, 17, 170 }, { 170, 1, 170 }, { 85, 2, 170 },
        { 14, 12, 168 }, { 16, 10, 160 }, { 18, 9, 162 }, { 12, 14, 168 }, { 20, 8, 160 }, { 24, 7, 168 }, { 27, 6, 162 },
        { 13.2, 12, 158 }, { 14.4, 11, 158 }, { 15.1, 11, 166 }, { 21.6, 7, 151 }, { 100, 1, 100 }, { 86, 1, 86 },
        { 0.5, 340, 170 }, { 169.6, 1, 170 }, { 100.4, 1, 101 } }) do
        local h = at(k[1])
        eq(h, k[3], "line " .. k[1])
        eq(h, math.floor(h), "line " .. k[1] .. ": a whole number")
        check(h <= 170, "line " .. k[1] .. ": taller than before")
        check(h >= k[1] - 1e-9, "line " .. k[1] .. ": under one line")
        -- At most half a unit from a whole number of lines (Edit Mode keeps whole units); one
        -- line alone is rounded up, so it is never cut.
        check(math.abs(h - k[2] * k[1]) <= 0.5 + 1e-9 or (k[2] == 1 and h == math.ceil(k[1])),
            "line " .. k[1] .. ": " .. h .. " is not " .. k[2] .. " lines")
    end
    -- What is no line: 170, as before.
    for _, bad in ipairs({ 0, -14, 171, 1000, math.huge, -math.huge, 0 / 0, "14", true, {} }) do
        eq(at(bad), 170, "a line of " .. tostring(bad))
    end
    -- Every height from a line between 1 and 170: never over 170, never under the line.
    for line = 1, 170, 0.37 do
        local h = at(line)
        check(h <= 170 and h >= line - 1e-9 and h == math.floor(h), "line " .. line .. " gives " .. h)
    end
    Plan.chatLine = nil
end)

test("chat height: the plan's chat rectangle, the notification over it and the written piece use it", function()
    local c, PE = T.new({})
    local Plan = PE.LayoutPlan
    local o = { slim = 1, arrange = 0 }
    local function chatPiece()
        for _, p in ipairs(Plan.Pieces(o)) do if p.system == "ChatFrame" then return p end end
    end
    Plan.chatLine = nil
    local full, toast, hub = Plan.Rects(o).chat, Plan.ToastRect(o), { Plan.HubSpot({ slim = 1, arrange = 0, b22Timers = 1 }) }
    local alone = Plan.Rects({ slim = 0, arrange = 0 }).chat -- without the edit box under it
    eq(alone[4] - alone[2], 170)
    eq({ chatPiece().settings.HeightHundreds, chatPiece().settings.HeightTensAndOnes }, { 1, 70 })
    Plan.chatLine = 14
    local r, t = Plan.Rects(o).chat, Plan.ToastRect(o)
    eq({ r[1], r[2], r[3] }, { full[1], full[2], full[3] }, "the chat's left, bottom and right")
    eq(r[4], full[4] - 2, "the chat's top: 168 high")
    eq({ t[2], t[4] }, { toast[2] - 2, toast[4] - 2 }, "the notification rides on the chat's top")
    eq({ chatPiece().settings.HeightHundreds, chatPiece().settings.HeightTensAndOnes }, { 1, 68 })
    eq({ chatPiece().settings.WidthHundreds, chatPiece().settings.WidthTensAndOnes }, { 4, 50 })
    -- A height under 100: no hundreds.
    Plan.chatLine = 86
    eq({ chatPiece().settings.HeightHundreds, chatPiece().settings.HeightTensAndOnes }, { 0, 86 })
    -- The PE button never stands lower than its spot over the full chat needs: it follows the
    -- chat's top down, or keeps its place.
    Plan.chatLine = 14
    local now = { Plan.HubSpot({ slim = 1, arrange = 0, b22Timers = 1 }) }
    eq({ now[1], now[2] }, { hub[1], hub[2] })
    check(now[3] <= hub[3] and now[3] >= hub[3] - 2, "the PE button moved by more than the chat's top did")
    Plan.chatLine = nil
end)

---------------------------------------------------------------------------
-- In the stand-in client: the line is read, the chat written once
---------------------------------------------------------------------------

test("chat height: at the game's default text size the chat stays 170: no write, no reload, nothing in the record", function()
    local c, PE, m = H.placed()
    local Plan = PE.LayoutPlan
    eq(Plan.chatLine, 17)
    eq(Plan.ChatHeight(), 170)
    eq(H.written(c), 170)
    eq(m.opts.b22Wrote.chatH, nil, "the record names a height")
    eq(H.layoutCalls(c), 0, "the second login wrote the layout")
    eq(H.reloadReason(PE), nil)
    eq(H.lines(c, "chat height"), { "chat height: one line is 17 high; planned 170 high (was 170)" })
    c:assertClean()
    -- A third login: nothing again.
    local c3, PE3 = H.relogin(c)
    c3:advance(1)
    eq(H.layoutCalls(c3), 0)
    eq(H.reloadReason(PE3), nil)
    eq(#PE3.reloadReasons, 0)
end)

test("chat height: a layout made with another text size holds the whole-line height from the start", function()
    -- (The stand-in's lines at 12 and 20 fill 170 exactly, as at 18: those stay 170.)
    for _, size in ipairs({ 14, 16, 24, 27 }) do
        local c, PE, m = H.placed({ size = size })
        local want = H.height(size)
        check(want < 170, size .. ": the stand-in's line fills 170")
        eq(PE.LayoutPlan.ChatHeight(), want, "size " .. size)
        eq(H.written(c), want, "size " .. size .. ": written")
        eq(m.opts.b22Wrote.chatH, want, "size " .. size .. ": the record")
        eq(H.layoutCalls(c), 0, "size " .. size .. ": the second login wrote the layout")
        eq(H.reloadReason(PE), nil, "size " .. size)
    end
end)

test("chat height: a chat text size changed since the layout was written: the chat is written once at the next login, then never again", function()
    local c, PE, m = H.placed()
    eq(H.written(c), 170)
    -- The player picks 14 in the session: nothing is written now (the session keeps its line).
    c.env.FCF_SetChatWindowFontSize(nil, c.chatWindows[1], 14)
    PE:RefreshSettings()
    c:advance(1)
    eq(H.layoutCalls(c), 0, "written in the session")
    eq(PE.LayoutPlan.ChatHeight(), 170, "the session's plan changed")
    -- The next login: one write, the reload asked for, the record takes the height.
    local c2, PE2, m2 = H.relogin(c, { size = 14 })
    c2:advance(1)
    local want = H.height(14)
    eq(want, 159)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write")
    eq(H.reloadReason(PE2), "Reload to finish the layout change.")
    eq(H.written(c2), want)
    eq(m2.opts.b22Wrote.chatH, want)
    eq(#H.lines(c2, "in step: the layout was last written with other settings (the screen's size)"), 1, T.show(H.lines(c2, "in step")))
    eq(H.lines(c2, "chat height"), { "chat height: one line is 13.2 high; planned 159 high (was 170)" })
    c2:assertClean()
    -- After the reload, and the login after that: nothing.
    local c3, PE3 = H.relogin(c2, { size = 14 })
    c3:advance(1)
    eq(H.layoutCalls(c3), 0, "written again")
    eq(H.reloadReason(PE3), nil)
    eq(H.written(c3), want)
    local c4, PE4 = H.relogin(c3, { size = 14 })
    c4:advance(1)
    eq(H.layoutCalls(c4), 0, "written again at the third login")
    eq(H.reloadReason(PE4), nil)
    -- Back to 18: written once more, and the record forgets the height.
    local c5, PE5, m5 = H.relogin(c4)
    c5:advance(1)
    eq(#c5:callsTo("C_EditMode.SaveLayouts"), 1, "back at 18")
    eq(H.written(c5), 170)
    eq(m5.opts.b22Wrote.chatH, nil)
    local c6 = H.relogin(c5)
    c6:advance(1)
    eq(H.layoutCalls(c6), 0)
end)

test("chat height: in a fight nothing is read; the line is read and the chat written once the fight is over", function()
    local c, PE, m = H.placed()
    local reads = 0
    local c2, PE2, m2 = H.relogin(c, { size = 14, fight = true, setup = function(cl)
        local frame = cl.chatWindows[1]
        local real = frame.GetFont
        rawset(frame, "GetFont", function(...) reads = reads + 1 return real(...) end)
    end })
    c2:advance(1)
    eq(reads, 0, "the chat's font was read in a fight")
    eq(PE2.LayoutPlan.chatLine, nil)
    eq(PE2.LayoutPlan.ChatHeight(), 170)
    eq(H.layoutCalls(c2), 0, "written in a fight")
    eq(#H.lines(c2, "chat height"), 0)
    c2:leaveCombat()
    c2:advance(1)
    check(reads > 0, "not read after the fight")
    eq(PE2.LayoutPlan.ChatHeight(), 159)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write after the fight")
    eq(H.written(c2), 159)
    eq(m2.opts.b22Wrote.chatH, 159)
    -- Once the record was compared the session reads no more.
    local after = reads
    for _ = 1, 5 do
        c2:fire("PLAYER_ENTERING_WORLD")
        c2:advance(1)
    end
    eq(reads, after, "read again in the session")
    c2:assertClean()
end)

test("chat height: an answer that is hidden, junk or raises means no line: the chat stays 170 and nothing is written", function()
    local cases = {
        { "a hidden line", function(c) return c:secret(13.2) end, "the line height is hidden" },
        { "no number", function() return "13.2" end, "the line height is no number" },
        { "nothing", function() return nil end, "the line height is nothing" },
        { "zero", function() return 0 end, "the line height is zero" },
        { "under zero", function() return -13.2 end, "the line height is not above zero" },
        { "endless", function() return math.huge end, "the line height is endless" },
        { "raises", function() error("no line") end, "the line height could not be read" },
    }
    for _, case in ipairs(cases) do
        local base = H.placed()
        local c, PE, m = H.relogin(base, { size = 14, setup = function(cl)
            local make = cl.env.CreateFrame
            rawset(cl.env, "CreateFrame", function(...)
                local f = make(...)
                local makeText = f.CreateFontString
                if type(makeText) == "function" then
                    rawset(f, "CreateFontString", function(...)
                        local fs = makeText(...)
                        rawset(fs, "GetLineHeight", function() return case[2](cl) end)
                        return fs
                    end)
                end
                return f
            end)
        end })
        c:advance(1)
        eq(PE.LayoutPlan.chatLine, nil, case[1])
        eq(PE.LayoutPlan.ChatHeight(), 170, case[1])
        eq(H.layoutCalls(c), 0, case[1] .. ": written")
        eq(H.reloadReason(PE), nil, case[1])
        eq(m.opts.b22Wrote.chatH, nil, case[1])
        -- 0.31.0 (review): the line names the step that failed.
        eq(H.lines(c, "chat height"), { "chat height: no line height read: " .. case[3] .. "; planned 170 high as before" }, case[1])
        for _, e in ipairs(PE.errors) do
            check(not tostring(e.msg):find("ControllerLayout", 1, true), case[1] .. ": " .. tostring(e.msg))
        end
    end
    -- The chat's font itself hidden, missing or raising: the same.
    -- 0.31.0 (review): and our own text not made, or the font refused on it; each names its reason.
    local whys = {
        ["hidden size"] = "the chat's font is hidden", ["no size"] = "the chat's font could not be read",
        ["raises"] = "the chat's font could not be read", ["no chat window"] = "the chat's font could not be read",
        ["no text"] = "our text could not be made", ["font refused"] = "the font was refused on our text",
    }
    for _, how in ipairs({ "hidden size", "no size", "raises", "no chat window", "no text", "font refused" }) do
        local base = H.placed()
        local c, PE, m = H.relogin(base, { size = 14, setup = function(cl)
            local frame = cl.chatWindows[1]
            if how == "no chat window" then rawset(cl.env, "DEFAULT_CHAT_FRAME", nil) return end
            if how == "no text" or how == "font refused" then
                local make = cl.env.CreateFrame
                rawset(cl.env, "CreateFrame", function(...)
                    local f = make(...)
                    local makeText = f.CreateFontString
                    if type(makeText) == "function" then
                        rawset(f, "CreateFontString", function(...)
                            if how == "no text" then error("no text") end
                            local fs = makeText(...)
                            rawset(fs, "SetFont", function() error("no font") end)
                            return fs
                        end)
                    end
                    return f
                end)
                return
            end
            rawset(frame, "GetFont", function()
                if how == "raises" then error("no font") end
                return "Fonts\\ARIALN.TTF", how == "hidden size" and cl:secret(14) or nil, ""
            end)
        end })
        c:advance(1)
        eq(PE.LayoutPlan.ChatHeight(), 170, how)
        eq(H.layoutCalls(c), 0, how .. ": written")
        eq(m.opts.b22Wrote.chatH, nil, how)
        eq(H.lines(c, "chat height"), { "chat height: no line height read: " .. whys[how] .. "; planned 170 high as before" }, how)
    end
end)

-- 0.31.0 (review): no line read means no change. A layout written 159 high stays 159 at a login
-- where the line cannot be read: nothing is written, no reload is asked for, the record stays.
test("chat height: a login where the line cannot be read keeps the recorded height: nothing written, nothing asked", function()
    -- The layout written at chat text size 14: 159 high, recorded.
    local a = H.placed({ size = 14 })
    eq(H.written(a), 159)
    local function failing(cl)
        local make = cl.env.CreateFrame
        rawset(cl.env, "CreateFrame", function(...)
            local f = make(...)
            local makeText = f.CreateFontString
            if type(makeText) == "function" then
                rawset(f, "CreateFontString", function(...)
                    local fs = makeText(...)
                    rawset(fs, "GetLineHeight", function() return nil end)
                    return fs
                end)
            end
            return f
        end)
    end
    local c, PE, m = H.relogin(a, { size = 14, setup = failing })
    c:advance(1)
    eq(PE.LayoutPlan.chatLine, nil)
    eq(H.layoutCalls(c), 0, "written at the failed read")
    eq(H.reloadReason(PE), nil, "a reload asked for at the failed read")
    eq(H.written(c), 159, "the chat was written back")
    eq(m.opts.b22Wrote.chatH, 159, "the record")
    eq(PE.LayoutPlan.ChatHeight(), 159, "the plan keeps the recorded height")
    eq(H.lines(c, "chat height"), { "chat height: no line height read: the line height is nothing; planned 159 high as recorded" })
    eq(#H.lines(c, "in step"), 0, T.show(H.lines(c, "in step")))
    c:assertClean()
    -- The next good read with the same height: nothing again.
    local c2, PE2, m2 = H.relogin(c, { size = 14 })
    c2:advance(1)
    eq(PE2.LayoutPlan.ChatHeight(), 159)
    eq(H.layoutCalls(c2), 0, "written at the next good read")
    eq(H.reloadReason(PE2), nil)
    eq(m2.opts.b22Wrote.chatH, 159)
    c2:assertClean()
    -- A device with no record keeps 170 (the test above); a failed read then a good one of
    -- another height is written once, as any change of the chat text size.
    local c3 = H.relogin(c2, { size = 14, setup = failing })
    c3:advance(1)
    eq(H.layoutCalls(c3), 0)
    local c4, PE4, m4 = H.relogin(c3, { size = 16 })
    c4:advance(1)
    eq(#c4:callsTo("C_EditMode.SaveLayouts"), 1, "the new height is written once")
    eq(H.height(16), 166)
    eq(H.written(c4), 166)
    eq(m4.opts.b22Wrote.chatH, 166)
end)

test("chat height: one hidden text of our own is made, once; the chat window's own line functions are never called", function()
    local made = 0
    local c, PE, m = H.client({ size = 14, setup = function(cl)
        local frame = cl.chatWindows[1]
        for _, name in ipairs({ "GetSpacing", "SetSpacing", "CalculateLineSpacing", "CalculateNumVisibleLines", "AcquireFontString",
            "GetFontObject", "GetNumVisibleLines", "SetHeight", "SetSize" }) do
            rawset(frame, name, function() error("the addon called the chat window's " .. name) end)
        end
        local make = cl.env.CreateFrame
        rawset(cl.env, "CreateFrame", function(...)
            local f = make(...)
            local makeText = f.CreateFontString
            if type(makeText) == "function" then
                rawset(f, "CreateFontString", function(...)
                    local fs = makeText(...)
                    local real = fs.GetLineHeight
                    rawset(fs, "GetLineHeight", function(...) made = made + 1 rawset(fs, "peLineText", true) return real(...) end)
                    return fs
                end)
            end
            return f
        end)
    end })
    c:advance(1)
    check(made > 0, "no line read")
    local texts = 0
    for _, rec in ipairs(c:frames()) do
        for _, region in ipairs(c._state(rec.frame).regions or {}) do
            if rawget(region, "peLineText") then
                texts = texts + 1
                check(not rec.frame:IsVisible(), "the text's frame shows")
            end
        end
    end
    eq(texts, 1, "texts of ours that were measured")
    eq(PE.LayoutPlan.ChatHeight(), 159)
    eq(#PE.errors, 0, T.show(PE.errors))
    eq(#c.errors, 0)
end)

return { known = KNOWN_FAILURES }
