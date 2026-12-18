local Mock = require("spec.mock.wow")

local STRAT, SCHOLO = 329, 289
local G = 10000 -- kobber per gull

local function lastRun(m) local r = m:db().runs return r[#r] end
local function lastSession(m) local s = m:db().sessions return s[#s] end

local function newGame(opts)
    local m = Mock.new()
    if opts and opts.ah then m.ah = opts.ah end
    m:load()
    m:fire("PLAYER_ENTERING_WORLD", true, false)
    return m
end

describe("runs", function()
    it("starter i en instance og avsluttes når du går ut levende", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        assert.is_not_nil(m:db().current)
        assert.equals(STRAT .. ":1", m:db().current.key)
        m:advance(300)
        m.money = 50 * G
        m:zoneOut()
        assert.is_nil(m:db().current)
        local r = lastRun(m)
        assert.equals(300, r.dur)
        assert.equals(50 * G, r.gold)
    end)

    it("tracker ikke under minLevel", function()
        local m = newGame()
        m.level = 59
        m:zoneIn("Stratholme", STRAT, 1)
        assert.is_nil(m:db().current)
    end)

    it("lagrer ikke runs kortere enn minDuration", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(10)
        m:zoneOut()
        assert.equals(0, #m:db().runs)
    end)

    it("ghost-run ut og inn igjen fortsetter samme run", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(200)
        m.dead = true
        m:zoneOut()                -- slipper ånden, havner på kirkegården
        assert.is_not_nil(m:db().current)
        m:advance(60)
        m:zoneIn("Stratholme", STRAT, 1)
        m.dead = false
        m:advance(100)
        m:zoneOut()
        assert.equals(1, #m:db().runs)
        assert.equals(360, lastRun(m).dur)
    end)

    it("gjenopplivet ute (spirit healer) avslutter runen", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m.dead = true
        m:zoneOut()
        m.dead = false
        m:fire("PLAYER_UNGHOST")
        assert.is_nil(m:db().current)
        assert.equals(1, #m:db().runs)
    end)

    it("/reload fortsetter runen og trekker fra tiden addonen var borte", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:logout()
        m:advance(40, true)        -- 40 sek borte
        m:load()
        m:fire("PLAYER_ENTERING_WORLD", false, true)
        m:advance(50)
        m:zoneOut()
        assert.equals(1, #m:db().runs)
        assert.equals(150, lastRun(m).dur)
    end)

    it("relog etter mer enn resumeWindow avslutter den gamle runen ved lastSeen", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:logout()
        m:advance(3600, true)
        m:load()
        m:fire("PLAYER_ENTERING_WORLD", true, false)
        assert.equals(1, #m:db().runs)
        assert.equals(100, lastRun(m).dur)
        assert.is_not_nil(m:db().current) -- ny run, du står fortsatt inne
    end)

    it("lang lasteskjerm trekkes ikke fra tiden", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m.dead = true
        m:zoneOut()
        m:advance(60)
        m.dead = false
        m:enterInstance("Stratholme", STRAT, 1)
        m:advance(30, true)        -- 30 sek lasteskjerm uten ticker
        m:fire("PLAYER_ENTERING_WORLD", false, false)
        m:advance(10)
        m:zoneOut()
        assert.equals(200, lastRun(m).dur)
    end)
end)

describe("farm-økter", function()
    it("teller tid mellom runs og avsluttes ved utgang etter timeout (20 min)", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(300)
        m:zoneOut()
        m:advance(120)             -- reset og løp inn igjen
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(300)
        m.money = 100 * G
        m:zoneOut()
        m:advance(1199)
        assert.is_not_nil(m:db().session)
        m:advance(2)
        assert.is_nil(m:db().session)
        local s = lastSession(m)
        assert.equals(2, s.runs)
        assert.equals(720, s.dur)  -- slutter da du gikk ut, ikke etter timeout
        assert.equals(100 * G, s.gold)
        assert.same({ STRAT .. ":1" }, s.order)
        assert.equals(720, s.dungeons[STRAT .. ":1"].dur)
    end)

    it("fortsetter på tvers av dungeons og deler opp per dungeon", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(600)
        m.money = 40 * G
        m:zoneOut()
        m:advance(60)
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(600)
        m.money = 100 * G
        m:zoneOut()
        m:advance(300)             -- reiser til Scholo (300 sek, -5g i reparasjon)
        m.money = 95 * G
        m:zoneIn("Scholomance", SCHOLO, 1)
        assert.equals(0, #m:db().sessions)
        m:advance(900)
        m.money = 175 * G
        m:zoneOut()
        m:slash("end")
        local s = lastSession(m)
        assert.equals(3, s.runs)
        assert.same({ STRAT .. ":1", SCHOLO .. ":1" }, s.order)
        local strat, scholo = s.dungeons[STRAT .. ":1"], s.dungeons[SCHOLO .. ":1"]
        assert.equals(2, strat.runs)
        assert.equals(1260, strat.dur)
        assert.equals(100 * G, strat.gold)
        assert.equals(1, scholo.runs)
        assert.equals(900, scholo.dur)
        assert.equals(80 * G, scholo.gold)
        assert.equals(2460, s.dur)
        assert.equals(175 * G, s.gold)
        -- runsene er koblet til økten
        local runs = m.ns.Tracking.sessionRuns(s.id)
        assert.equals(3, #runs)
    end)

    it("samme dungeon to ganger i en økt (A, B, A) slås sammen", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:zoneOut()
        m:zoneIn("Scholomance", SCHOLO, 1)
        m:advance(100)
        m:zoneOut()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:zoneOut()
        m:slash("end")
        local s = lastSession(m)
        assert.same({ STRAT .. ":1", SCHOLO .. ":1" }, s.order)
        assert.equals(2, s.dungeons[STRAT .. ":1"].runs)
        assert.equals(200, s.dungeons[STRAT .. ":1"].dur)
    end)

    it("ulik difficulty er egen dungeon i økten", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:zoneOut()
        m:zoneIn("Stratholme", STRAT, 2)
        assert.equals(STRAT .. ":2", m:db().current.key)
        m:advance(100)
        m:zoneOut()
        m:slash("end")
        assert.equals(2, #lastSession(m).order)
    end)

    it("/reload mellom runs trekker fra tiden borte også i dungeon-delen", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:zoneOut()
        m:advance(50)
        m:logout()
        m:advance(200, true)
        m:load()
        m:fire("PLAYER_ENTERING_WORLD", false, true)
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:zoneOut()
        m:slash("end")
        local s = lastSession(m)
        assert.equals(250, s.dur)
        assert.equals(250, s.dungeons[STRAT .. ":1"].dur)
    end)

    it("/gft Økt stopp med stor Ø avslutter økten", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:zoneOut()
        m:slash("Økt stopp")
        assert.is_nil(m:db().session)
        assert.equals(1, #m:db().sessions)
    end)
end)

describe("loot-logg og topp 3", function()
    it("lagrer loot per run, også items solgt midt i runen", function()
        local m = newGame()
        m:defineItem(6001, 10 * G, "Righteous Orb")
        m:defineItem(6002, 1 * G, "Runecloth")
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 6001, 2)
        m:putItem(0, 2, 6002, 5)
        m:bagsChanged()
        m:advance(60)
        m:removeItem(0, 2)         -- selger runecloth til vendor
        m.money = 5 * G
        m:bagsChanged()
        m:advance(60)
        m:zoneOut()
        local r = lastRun(m)
        assert.equals(2, #r.loot)
        assert.equals(2, r.loot[1].n)
        assert.equals(20 * G, r.loot[1].value)
        assert.truthy(r.loot[1].link:find("Righteous Orb", 1, true))
        assert.equals(5, r.loot[2].n)
        assert.equals(25 * G, r.gold + r.items)
    end)

    it("topRuns gir de tre beste på tvers av dungeons", function()
        local m = newGame()
        local values = { 10, 50, 30, 70, 20 }
        for i, v in ipairs(values) do
            m:zoneIn(i % 2 == 0 and "Scholomance" or "Stratholme", i % 2 == 0 and SCHOLO or STRAT, 1)
            m:advance(100)
            m.money = m.money + v * G
            m:zoneOut()
        end
        local top = m.ns.Tracking.topRuns(nil, 3)
        assert.equals(3, #top)
        assert.equals(70 * G, top[1].gold)
        assert.equals(50 * G, top[2].gold)
        assert.equals(30 * G, top[3].gold)
        local strat = m.ns.Tracking.topRuns(STRAT .. ":1", 3)
        assert.equals(30 * G, strat[1].gold)
    end)
end)

describe("historikkvindu", function()
    it("alle visninger kan åpnes uten feil", function()
        local m = newGame()
        m:defineItem(7001, 3 * G)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 7001, 1)
        m:bagsChanged()
        m:advance(100)
        m:zoneOut()
        m:zoneIn("Scholomance", SCHOLO, 1)
        m:advance(100)
        m:zoneOut()
        m:slash("end")
        for _, cmd in ipairs({ "", "", "history", "all", "sessions", "session 1", "session", "top", "top here",
            "hist", "alle", "økt", "help", "ah", "auto", "timeout 15", "minlevel 60" }) do
            assert.has_no.errors(function() m:slash(cmd) end, cmd)
        end
        assert.equals(900, m:db().settings.sessionTimeout)
        assert.has_no.errors(function() m.ns.UI.ShowHistory("session", lastSession(m).id) end)
    end)

    it("åpner aktiv økt mens du er i en run", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(100)
        m:zoneOut()
        m:zoneIn("Stratholme", STRAT, 1)
        assert.has_no.errors(function() m:slash("session") end)
        assert.has_no.errors(function() m:advance(5) end)
    end)
end)

describe("loot-verdi", function()
    it("vendor-salg inne i instancen gir ~0 netto", function()
        local m = newGame()
        m:defineItem(1001, 5 * G)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 1001, 1)
        m:bagsChanged()
        m:advance(60)
        assert.equals(5 * G, m:db().current.items)
        m:removeItem(0, 1)          -- selger til vendor
        m.money = m.money + 5 * G
        m:bagsChanged()
        m:advance(1)
        local c = m:db().current
        assert.equals(0, c.items)
        assert.equals(5 * G, c.gold)
    end)

    it("items du hadde fra før teller ikke", function()
        local m = newGame()
        m:defineItem(1002, 3 * G)
        m:putItem(0, 1, 1002, 20)
        m:zoneIn("Stratholme", STRAT, 1)
        m:advance(60)
        assert.equals(0, m:db().current.items)
    end)

    it("spec-bytte midt i en run endrer ikke verdien", function()
        local m = newGame()
        m:defineItem(1003, 2 * G)
        m:defineItem(1004, 1 * G)
        m:putItem(0, 1, 1003, 1, { bound = true })
        m.equipped[5] = m:link(1004)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 2, 1003, 1, { bound = true })
        m:bagsChanged()
        m:advance(10)
        assert.equals(2 * G, m:db().current.items)
        m:changeSpec(2)
        m:bagsChanged()
        m:advance(1)
        assert.equals(2 * G, m:db().current.items)
    end)

    it("å ta på seg en BoE du lootet beholder AH-verdien", function()
        local m = newGame({ ah = { [2001] = 100 * G } })
        m:defineItem(2001, 1 * G)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 2001, 1, { bound = false })
        m:bagsChanged()
        m:advance(1)
        assert.equals(95 * G, m:db().current.items)
        m:equipFromBag(0, 1, 5)
        m:bagsChanged()
        m:advance(1)
        assert.equals(95 * G, m:db().current.items)
    end)

    it("bytte ut gear du hadde på deg gir 0", function()
        local m = newGame()
        m:defineItem(3001, 4 * G)
        m:defineItem(3002, 6 * G)
        m.equipped[5] = m:link(3001)
        m:putItem(0, 1, 3002, 1, { bound = true })
        m:zoneIn("Stratholme", STRAT, 1)
        -- bytt: 3002 på, 3001 i bagen
        m.equipped[5] = m:link(3002)
        m:removeItem(0, 1)
        m:putItem(0, 1, 3001, 1, { bound = true })
        m:bagsChanged()
        m:advance(1)
        assert.equals(0, m:db().current.items)
    end)
end)

describe("prising", function()
    it("uten Auctionator brukes vendorpris", function()
        local m = newGame()
        m:defineItem(4001, 2 * G)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 4001, 3)
        m:bagsChanged()
        m:advance(1)
        assert.equals(6 * G, m:db().current.items)
    end)

    it("med Auctionator brukes AH-pris × 0.95", function()
        local m = newGame({ ah = { [4002] = 20 * G } })
        m:defineItem(4002, 1 * G)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 4002, 2)
        m:bagsChanged()
        m:advance(1)
        assert.equals(38 * G, m:db().current.items)
    end)

    it("vendorpris er minimum selv med lav AH-pris", function()
        local m = newGame({ ah = { [4003] = 1 * G } })
        m:defineItem(4003, 5 * G)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 4003, 1)
        m:bagsChanged()
        m:advance(1)
        assert.equals(5 * G, m:db().current.items)
    end)

    it("soulbound items får vendorpris", function()
        local m = newGame({ ah = { [4004] = 50 * G } })
        m:defineItem(4004, 2 * G)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 4004, 1, { bound = true })
        m:bagsChanged()
        m:advance(1)
        assert.equals(2 * G, m:db().current.items)
    end)

    it("/gft ah slår av AH-priser", function()
        local m = newGame({ ah = { [4005] = 20 * G } })
        m:defineItem(4005, 1 * G)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 4005, 1)
        m:slash("ah")
        m:advance(1)
        assert.equals(1 * G, m:db().current.items)
    end)
end)

describe("migrering fra v2.0", function()
    it("gjør om gamle nøkler og legger utstyr i base", function()
        local m = Mock.new()
        m:defineItem(5001, 1 * G)
        m:defineItem(5002, 7 * G)
        m:enterInstance("Stratholme", STRAT, 1)
        m:putItem(0, 1, 5001, 4)
        m:putItem(0, 2, 5001, 1, { bound = true })
        m.equipped[1] = m:link(5002)
        local unbound = m.bags[0][1].hyperlink
        local bound = m.bags[0][2].hyperlink
        m.savedDB = {
            runs = {}, sessions = {}, settings = {}, lastKey = nil,
            current = {
                key = STRAT .. ":1", name = "Stratholme", diff = "Normal",
                startTime = m.now - 100, startMoney = 0, gold = 0, items = 0, lastSeen = m.now,
                base = { [unbound] = 3, [bound .. "#b"] = 1 },
            },
        }
        m:load()
        m:fire("PLAYER_ENTERING_WORLD", false, true)
        m:advance(1)
        local c = m:db().current
        assert.is_table(c.bound)
        -- 1 ny ubundet av 5001 er loot, utstyret (5002) er ikke det
        assert.equals(1 * G, c.items)
    end)
end)

describe("migrering av v2-økter", function()
    it("gjør hver gammel økt om til en farm-økt med én dungeon", function()
        local m = Mock.new()
        m.savedDB = {
            runs = { { key = STRAT .. ":1", name = "Stratholme", diff = "Normal", date = 1, dur = 600, gold = 50 * G, items = 0 } },
            sessions = { { key = STRAT .. ":1", name = "Stratholme", diff = "Normal", date = 1, dur = 900,
                gold = 50 * G, items = 0, runs = 1 } },
            settings = { sessionTimeout = 600 },
        }
        m:load()
        local db = m:db()
        assert.equals(3, db.version)
        local o = db.sessions[1]
        assert.is_number(o.id)
        assert.equals(900, o.dungeons[STRAT .. ":1"].dur)
        assert.equals(1200, db.settings.sessionTimeout)
        assert.equals(1, m.ns.Tracking.dungeonStats(STRAT .. ":1").n)
    end)

    it("aktiv v2-økt fortsetter som farm-økt", function()
        local m = Mock.new()
        m:enterInstance("Stratholme", STRAT, 1)
        m.savedDB = {
            runs = {}, sessions = {}, settings = {},
            session = { key = STRAT .. ":1", name = "Stratholme", diff = "Normal", startTime = m.now - 400,
                startMoney = 0, gold = 0, items = 0, runs = 1, lastSeen = m.now, base = {},
                exitTime = m.now - 100, exitGold = 0, exitItems = 0 },
        }
        m:load()
        m:fire("PLAYER_ENTERING_WORLD", false, true)
        m:advance(100)
        m:zoneOut()
        m:slash("end")
        local s = m:db().sessions[1]
        assert.equals(2, s.runs)
        assert.equals(2, s.dungeons[STRAT .. ":1"].runs)
        assert.equals(500, s.dungeons[STRAT .. ":1"].dur)
    end)
end)

describe("Auctionator-scan", function()
    it("ny scan tømmer pris-cachen", function()
        local m = newGame({ ah = { [8001] = 10 * G } })
        m:defineItem(8001, 1 * G)
        assert.is_function(m.dbUpdateCallback)
        m:zoneIn("Stratholme", STRAT, 1)
        m:putItem(0, 1, 8001, 1)
        m:bagsChanged()
        m:advance(1)
        assert.equals(9.5 * G, m:db().current.items)
        m.ah[8001] = 20 * G
        m.dbUpdateCallback()
        m:advance(1)
        assert.equals(19 * G, m:db().current.items)
    end)
end)

describe("lokalisering", function()
    it("bruker tysk tekst når klienten er deDE og engelsk ellers", function()
        local m = Mock.new()
        m.locale = "deDE"
        m:load()
        assert.equals("Fenster aus", m.ns.L["Window off"])
        assert.equals("Not translated", m.ns.L["Not translated"])
        local e = Mock.new()
        e:load()
        assert.equals("Window off", e.ns.L["Window off"])
    end)

    it("esMX bruker spansk", function()
        local m = Mock.new()
        m.locale = "esMX"
        m:load()
        assert.equals("Ventana desactivada", m.ns.L["Window off"])
    end)
end)

describe("secret values", function()
    it("slutter å oppdatere gull uten å krasje hvis GetMoney er secret", function()
        local m = newGame()
        m:zoneIn("Stratholme", STRAT, 1)
        m.money = 10 * G
        m:advance(1)
        m.secret = { [20 * G] = true }
        m.money = 20 * G
        assert.has_no.errors(function() m:advance(1) end)
        assert.equals(10 * G, m:db().current.gold)
    end)
end)
