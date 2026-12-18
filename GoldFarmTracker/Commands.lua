-- Slash-kommandoer. Engelske kommandoer, med de norske fra v2 som alias.
local _, ns = ...
local L = ns.L
local format = string.format
local T, UI = ns.Tracking, ns.UI

local function sessionByNumber(n)
    -- 1 = siste ferdige økt
    local s = ns.db.sessions
    local o = s[#s - n + 1]
    return o and o.id
end

local function help()
    ns.print(L["Commands:"])
    print("  /gft - " .. L["show/hide window"] .. "   /gft history - " .. L["runs in this/last dungeon"])
    print("  /gft all - " .. L["all dungeons ranked"] .. "   /gft sessions - " .. L["past farm sessions"])
    print("  /gft session N - " .. L["runs in session N (1 = latest)"])
    print("  /gft top [here] - " .. L["top 3 runs with their items"])
    print("  /gft new - " .. L["end run and start a new one"] .. "   /gft stop - " .. L["end run"])
    print("  /gft end - " .. L["end the farm session now"] .. "   /gft ah - " .. L["AH prices on/off"])
    print("  /gft timeout N - " .. L["minutes outside before the session ends"] .. "   /gft minlevel N")
    print("  /gft auto - " .. L["always show window / only during runs"] .. "   /gft reset confirm")
    print("  " .. L["Right-click the window for history, drag to move."])
end

local function endSession()
    T.finishRun(false)
    T.finishSession(false)
end

local handlers = {}

handlers[""] = function()
    ns.db.settings.show = not ns.db.settings.show
    ns.print(ns.db.settings.show and L["Window on"] or L["Window off"])
end
handlers.history = function() UI.ShowHistory("dungeon") end
handlers.all = function() UI.ShowHistory("all") end
handlers.sessions = function() UI.ShowHistory("sessions") end
handlers.session = function(arg)
    if arg == "stop" or arg == "end" or arg == "stopp" then return endSession() end
    local n = tonumber(arg)
    if n then
        local id = sessionByNumber(n)
        if id then return UI.ShowHistory("session", id) end
        return ns.print(L["Session not found."])
    end
    if ns.db.session then return UI.ShowHistory("session", ns.db.session.id) end
    UI.ShowHistory("sessions")
end
handlers["end"] = endSession
handlers.top = function(arg)
    local key
    if arg == "here" then
        key = (ns.db.current and ns.db.current.key) or ns.db.lastKey
    end
    UI.ShowHistory("top", key)
end
handlers.new = function()
    T.finishRun(false)
    T.checkZone(false)
    if not ns.db.current then ns.print(L["You are not in a tracked dungeon."]) end
end
handlers.stop = function() T.finishRun(false) end
handlers.ah = function()
    local s = ns.db.settings
    s.useAH = not s.useAH
    ns.Pricing.clear()
    if s.useAH and not ns.Pricing.hasAuctionator() then
        ns.print(L["AH prices on, but Auctionator is not loaded - using vendor price."])
    else
        ns.print(s.useAH and L["Loot is valued with Auctionator prices."] or L["Loot is valued with vendor price."])
    end
end
handlers.auto = function()
    local s = ns.db.settings
    s.onlyInRun = not s.onlyInRun
    ns.print(s.onlyInRun and L["Window shows only during runs/sessions."] or L["Window always shows."])
end
handlers.minlevel = function(arg)
    local n = tonumber(arg)
    if not n then return help() end
    ns.db.settings.minLevel = n
    ns.print(format(L["Tracking from level %d"], n))
end
handlers.timeout = function(arg)
    local n = tonumber(arg)
    if not n then return help() end
    ns.db.settings.sessionTimeout = n * 60
    ns.print(format(L["Sessions end after %d min outside a dungeon."], n))
end
handlers.reset = function(arg)
    if arg == "confirm" or arg == "ja" then
        wipe(ns.db.runs)
        wipe(ns.db.sessions)
        ns.db.lastKey = nil
        ns.print(L["All history deleted."])
    else
        ns.print(L["Type |cffffffff/gft reset confirm|r to delete all history."])
    end
end

-- Norske alias fra v2.
local ALIASES = {
    hist = "history", historikk = "history", alle = "all", ["økt"] = "session", okt = "session",
    ["økter"] = "sessions", ny = "new", stopp = "stop", slett = "reset", help = "?",
}

SLASH_GOLDFARMTRACKER1 = "/gft"
SlashCmdList.GOLDFARMTRACKER = function(msg)
    local cmd, arg = ns.lower(msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = ALIASES[cmd] or cmd
    local h = handlers[cmd]
    if h then h(arg) else help() end
    UI.update()
end
