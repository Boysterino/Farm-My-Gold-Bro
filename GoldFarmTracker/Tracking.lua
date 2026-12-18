-- Runs og farm-økter.
--
-- Run: fra du går inn i en dungeon til du går ut levende.
-- Farm-økt: alt fra første run til du har vært ute av alle dungeons i
-- sessionTimeout sekunder. Økten deles per dungeon via segmenter: et segment
-- er en sammenhengende periode i samme dungeon (fra første run starter til
-- siste run slutter), inkludert reset og løping inn/ut. Når du bytter
-- dungeon lukkes segmentet og legges til i session.dungeons[key].
local _, ns = ...
local L = ns.L
local format, max = string.format, math.max
local money, fmtTime, perMin, perHour, now = ns.money, ns.fmtTime, ns.perMin, ns.perHour, ns.now
local Bags = ns.Bags

local T = {}
ns.Tracking = T

local function settings() return ns.db.settings end

------------------------------------------------------------------------
-- Statistikk
------------------------------------------------------------------------
function T.runTotal(r) return r.gold + r.items end

-- Alle ferdige runs, eller bare i én dungeon (key).
function T.runStats(key)
    local s = { n = 0, total = 0, dur = 0, best = 0 }
    for _, r in ipairs(ns.db.runs) do
        if not key or r.key == key then
            local t = r.gold + r.items
            s.n, s.total, s.dur = s.n + 1, s.total + t, s.dur + r.dur
            s.best = max(s.best, perMin(t, r.dur))
        end
    end
    s.gpm = s.dur > 0 and perMin(s.total, s.dur) or 0
    s.perRun = s.n > 0 and s.total / s.n or 0
    return s
end

-- Tid i én dungeon på tvers av økter (inkl. reset), fra session.dungeons.
function T.dungeonStats(key)
    local s = { n = 0, total = 0, dur = 0, best = 0, runs = 0 }
    for _, o in ipairs(ns.db.sessions) do
        local d = o.dungeons and o.dungeons[key]
        if d then
            local t = d.gold + d.items
            s.n, s.total, s.dur, s.runs = s.n + 1, s.total + t, s.dur + d.dur, s.runs + d.runs
            s.best = max(s.best, perHour(t, d.dur))
        end
    end
    s.gph = s.dur > 0 and perHour(s.total, s.dur) or 0
    return s
end

-- Alle ferdige farm-økter.
function T.sessionStats()
    local s = { n = 0, total = 0, dur = 0, best = 0, runs = 0 }
    for _, o in ipairs(ns.db.sessions) do
        local t = o.gold + o.items
        s.n, s.total, s.dur, s.runs = s.n + 1, s.total + t, s.dur + o.dur, s.runs + o.runs
        s.best = max(s.best, perHour(t, o.dur))
    end
    s.gph = s.dur > 0 and perHour(s.total, s.dur) or 0
    return s
end

-- De n beste runsene (høyest total verdi), i én dungeon eller alle.
function T.topRuns(key, n)
    local list = {}
    for _, r in ipairs(ns.db.runs) do
        if not key or r.key == key then list[#list + 1] = r end
    end
    table.sort(list, function(a, b)
        local ta, tb = a.gold + a.items, b.gold + b.items
        if ta ~= tb then return ta > tb end
        return a.date > b.date
    end)
    for i = #list, (n or #list) + 1, -1 do list[i] = nil end
    return list
end

function T.sessionRuns(id)
    local list = {}
    for _, r in ipairs(ns.db.runs) do
        if r.session == id then list[#list + 1] = r end
    end
    return list
end

-- Alle dungeons du har runs i: { { key, name, diff }, ... }
function T.dungeonList()
    local seen, list = {}, {}
    for _, r in ipairs(ns.db.runs) do
        if not seen[r.key] then
            seen[r.key] = true
            list[#list + 1] = { key = r.key, name = r.name, diff = r.diff }
        end
    end
    return list
end

------------------------------------------------------------------------
-- Løpende verdier
------------------------------------------------------------------------
function T.refresh(force)
    local db = ns.db
    local dirty = force or ns.state.itemsDirty
    local m = ns.getMoney()
    local cur, sess = db.current, db.session
    if cur then
        if m then cur.gold = m - cur.startMoney end
        if dirty then cur.items = Bags.delta(cur, true) end
        cur.lastSeen = now()
    end
    if sess then
        if m then sess.gold = m - sess.startMoney end
        if dirty then sess.items = Bags.delta(sess, false) end
        sess.lastSeen = now()
    end
    if dirty and (cur or sess) then ns.state.itemsDirty = false end
end

------------------------------------------------------------------------
-- Segmenter (dungeon-deler av en økt)
------------------------------------------------------------------------
local function openSegment(sess, name, diff, key)
    sess.seg = {
        key = key, name = name, diff = diff, startTime = now(),
        gold = sess.gold, items = sess.items, runs = 0,
    }
end

local function closeSegment(sess)
    local seg = sess.seg
    if not seg then return end
    if seg.endTime and seg.runs > 0 then
        local d = sess.dungeons[seg.key]
        if not d then
            d = { name = seg.name, diff = seg.diff, dur = 0, gold = 0, items = 0, runs = 0 }
            sess.dungeons[seg.key] = d
            sess.order[#sess.order + 1] = seg.key
        end
        d.dur = d.dur + (seg.endTime - seg.startTime)
        d.gold = d.gold + (seg.endGold - seg.gold)
        d.items = d.items + (seg.endItems - seg.items)
        d.runs = d.runs + seg.runs
    end
    sess.seg = nil
end

------------------------------------------------------------------------
-- Økter
------------------------------------------------------------------------
local function startSession()
    local db = ns.db
    db.nextId = (db.nextId or 0) + 1
    db.session = {
        id = db.nextId, startTime = now(), startMoney = ns.getMoney() or 0,
        gold = 0, items = 0, runs = 0, lastSeen = now(), dungeons = {}, order = {},
    }
    db.session.base, db.session.bound = Bags.counts()
    ns.print("|cff80c0ff" .. L["New farm session started."] .. "|r")
end

-- useSnapshot: avslutt ved tidspunktet du sist gikk ut av en dungeon,
-- så ventetiden før timeout ikke trekker ned snittet.
function T.finishSession(useSnapshot)
    local db = ns.db
    local sess = db.session
    if not sess then return end
    local endT, gold, items
    if useSnapshot and sess.exitTime then
        endT, gold, items = sess.exitTime, sess.exitGold, sess.exitItems
    else
        T.refresh(true)
        endT, gold, items = now(), sess.gold, sess.items
    end
    closeSegment(sess)
    local dur = endT - sess.startTime
    if sess.runs > 0 and dur >= settings().minDuration then
        local prev = T.sessionStats()
        db.sessions[#db.sessions + 1] = {
            id = sess.id, date = sess.startTime, dur = dur, gold = gold, items = items,
            runs = sess.runs, dungeons = sess.dungeons, order = sess.order,
        }
        local gph = perHour(gold + items, dur)
        ns.print("|cff80c0ff" .. format(L["Farm session finished: %d runs in %d dungeons, %s in %s = %s/hour"],
            sess.runs, #sess.order, money(gold + items), fmtTime(dur), money(gph))
            .. "|r" .. ns.pctText(gph, prev.n > 0 and prev.gph))
        for _, key in ipairs(sess.order) do
            local d = sess.dungeons[key]
            ns.print("  " .. format(L["%s (%s): %d runs, %s in %s = %s/hour"], d.name, d.diff, d.runs,
                money(d.gold + d.items), fmtTime(d.dur), money(perHour(d.gold + d.items, d.dur))))
        end
        if prev.n > 0 and gph > prev.best then
            ns.print("|cff00ff00" .. L["New record farm session!"] .. "|r")
        end
    end
    db.session = nil
end

------------------------------------------------------------------------
-- Runs
------------------------------------------------------------------------
function T.startRun(name, diff, key)
    local db = ns.db
    if not db.session then startSession() end
    local sess = db.session
    T.refresh(true)
    if sess.seg and sess.seg.key ~= key then closeSegment(sess) end
    if not sess.seg then openSegment(sess, name, diff, key) end
    sess.exitTime = nil
    ns.Pricing.clear() -- plukk opp nye AH-priser
    db.current = {
        key = key, name = name, diff = diff, session = sess.id,
        startTime = now(), startMoney = ns.getMoney() or 0,
        gold = 0, items = 0, lastSeen = now(), peak = {},
    }
    db.current.base, db.current.bound = Bags.counts()
    ns.print(format(L["Run %d started: |cffffffff%s|r (%s)"], sess.runs + 1, name, diff))
end

function T.finishRun(stale)
    local db = ns.db
    local cur = db.current
    if not cur then return end
    if not stale then T.refresh(true) end
    local endT = stale and (cur.lastSeen or cur.startTime) or now()
    local dur = endT - cur.startTime
    local total = cur.gold + cur.items
    local sess = db.session

    if dur >= settings().minDuration then
        local prev = T.runStats(cur.key)
        local loot = Bags.lootList(cur, settings().lootPerRun)
        db.runs[#db.runs + 1] = {
            key = cur.key, name = cur.name, diff = cur.diff, session = cur.session,
            date = cur.startTime, dur = dur, gold = cur.gold, items = cur.items, loot = loot,
        }
        db.lastKey = cur.key
        if sess then
            sess.runs = sess.runs + 1
            if sess.seg then sess.seg.runs = sess.seg.runs + 1 end
        end

        local gpm = perMin(total, dur)
        ns.print(format(L["Run #%d in %s: |cffffffff%s|r (gold %s, loot %s) in %s = %s/min"],
            prev.n + 1, cur.name, money(total), money(cur.gold), money(cur.items),
            fmtTime(dur), money(gpm)) .. ns.pctText(gpm, prev.n > 0 and prev.gpm))
        if loot[1] then
            ns.print(format(L["Best item: %s x%d (%s)"], loot[1].link, loot[1].n, money(loot[1].value)))
        end
        if prev.n > 0 then
            ns.print(format(L["Average per run here: %s - best: %s/min"], money(prev.perRun), money(prev.best))
                .. (gpm > prev.best and ("  |cff00ff00" .. L["NEW RECORD!"] .. "|r") or ""))
        end
    end
    if sess then
        sess.exitTime, sess.exitGold, sess.exitItems = endT, sess.gold, sess.items
        if sess.seg then
            sess.seg.endTime, sess.seg.endGold, sess.seg.endItems = endT, sess.gold, sess.items
        end
    end
    db.current = nil
end

------------------------------------------------------------------------
-- Sone
------------------------------------------------------------------------
function T.trackedInstance()
    local inInst, iType = IsInInstance()
    if not inInst then return nil end
    if iType ~= "party" and iType ~= "raid" and iType ~= "scenario" then return nil end
    if UnitLevel("player") < settings().minLevel then return nil end
    local name, _, diffID, diffName, _, _, _, instID = GetInstanceInfo()
    return name, (diffName and diffName ~= "" and diffName or "Normal"), instID .. ":" .. diffID
end

local function shift(t, gap, a, b)
    if t[a] then t[a] = t[a] + gap end
    if t[b] then t[b] = t[b] + gap end
end

-- loggedIn = true etter innlogging eller /reload. Da var addonen borte, og
-- tiden siden lastSeen trekkes fra. Ellers er det en vanlig lasteskjerm
-- (inn/ut av instance, ghost-run), og den tiden teller som spilletid.
function T.checkZone(loggedIn)
    local db = ns.db
    local name, diff, key = T.trackedInstance()

    local sess = db.session
    if sess and loggedIn then
        local sgap = max(now() - (sess.lastSeen or 0), 0)
        if sgap > settings().sessionTimeout then
            -- Lenge siden sist (f.eks. logget inn neste dag): avslutt gammelt.
            if db.current then T.finishRun(true) end
            T.finishSession(true)
        elseif sgap > 0 then
            shift(sess, sgap, "startTime", "exitTime")
            if sess.seg then shift(sess.seg, sgap, "startTime", "endTime") end
            sess.lastSeen = now()
        end
    end

    local cur = db.current
    local gap = (cur and loggedIn) and max(now() - (cur.lastSeen or 0), 0) or 0
    local stale = cur and gap > settings().resumeWindow

    if name then
        if cur and cur.key == key and not stale then
            -- Samme run fortsetter (reload, relog, ghost-run tilbake).
            cur.startTime = cur.startTime + gap
            cur.lastSeen = now()
        else
            if cur then T.finishRun(stale) end
            T.startRun(name, diff, key)
        end
        ns.state.itemsDirty = true
    elseif cur then
        if stale then
            T.finishRun(true)
        elseif not UnitIsDeadOrGhost("player") then
            T.finishRun(false)
        end
        -- Er du død/ghost fortsetter runen til du er tilbake inne.
    end
end

-- Kalles hvert sekund.
function T.tick()
    T.refresh(false)
    local sess = ns.db.session
    if sess and not ns.db.current and sess.exitTime
        and now() - sess.exitTime > settings().sessionTimeout then
        T.finishSession(true)
    end
end

------------------------------------------------------------------------
-- Migrering av SavedVariables
------------------------------------------------------------------------
function T.migrate(db)
    db.runs = db.runs or {}
    db.sessions = db.sessions or {}
    db.settings = db.settings or {}
    local version = db.version or 2

    if version < 3 then
        -- v2: én økt per dungeon. Gjør hver gammel økt om til en farm-økt
        -- med én dungeon.
        db.nextId = db.nextId or 0
        for _, o in ipairs(db.sessions) do
            if not o.id then
                db.nextId = db.nextId + 1
                o.id = db.nextId
                o.dungeons = { [o.key] = {
                    name = o.name, diff = o.diff, dur = o.dur, gold = o.gold, items = o.items, runs = o.runs,
                } }
                o.order = { o.key }
            end
        end
        local s = db.session
        if s and not s.dungeons then
            db.nextId = db.nextId + 1
            s.id = db.nextId
            s.dungeons, s.order = {}, {}
            s.seg = {
                key = s.key, name = s.name, diff = s.diff, startTime = s.startTime,
                gold = 0, items = 0, runs = s.runs,
                endTime = s.exitTime, endGold = s.exitGold, endItems = s.exitItems,
            }
            s.key, s.name, s.diff = nil, nil, nil
            if db.current then db.current.session = s.id end
        end
        if db.current then db.current.peak = db.current.peak or {} end
        -- 10 min var standard i v2; ny standard er 20 min.
        if db.settings.sessionTimeout == 600 then db.settings.sessionTimeout = nil end
        db.version = 3
    end

    Bags.migrate(db.current)
    Bags.migrate(db.session)
    for k, v in pairs(ns.DEFAULTS) do
        if db.settings[k] == nil then db.settings[k] = v end
    end
end
