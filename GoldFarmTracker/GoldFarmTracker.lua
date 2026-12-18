-- Gold Farm Tracker (WoW: Forever)
-- Tracker hver dungeon ID (+ difficulty) for seg:
--   * hver run individuelt (gull + verdi av loot)
--   * sammenhengende økter per dungeon (inkl. reset/løping mellom runs)
--   * snitt per run, gull per time, rekorder
-- Loot verdsettes med Auctionator-priser hvis Auctionator er installert,
-- ellers vendorpris. Soulbound items får alltid vendorpris.

local ADDON = ...
local PREFIX = "|cffffd100[GFT]|r "
local format, floor, max, abs = string.format, math.floor, math.max, math.abs

local DB, cur, sess    -- DB = GoldFarmTrackerDB, cur = aktiv run, sess = aktiv økt
local frame, hist
local itemsDirty = true
local priceCache = {}

local DEFAULTS = {
    minLevel       = 60,  -- tracker bare level 60-karakterer
    minDuration    = 30,  -- runs/økter kortere enn dette (sek) lagres ikke
    resumeWindow   = 600, -- /reload eller relog innen 10 min fortsetter samme run
    sessionTimeout = 600, -- økten avsluttes etter 10 min ute uten ny run
    useAH          = true,-- bruk Auctionator-priser når tilgjengelig
    ahCut          = 0.95,-- AH tar 5 %
    show           = true,
    onlyInRun      = true,-- skjul vinduet når ingen run/økt er aktiv
}

------------------------------------------------------------------------
-- Hjelpefunksjoner
------------------------------------------------------------------------
local function now() return time() end

local function money(c)
    c = floor((c or 0) + 0.5)
    local sign = c < 0 and "-" or ""
    c = abs(c)
    local g, s = floor(c / 10000), floor((c % 10000) / 100)
    if g >= 100 then
        return sign .. BreakUpLargeNumbers(g) .. "|cffffd700g|r"
    end
    return format("%s%d|cffffd700g|r %d|cffc7c7cfs|r", sign, g, s)
end

local function fmtTime(sec)
    sec = floor(sec or 0)
    local h, m, s = floor(sec / 3600), floor((sec % 3600) / 60), sec % 60
    if h > 0 then return format("%d:%02d:%02d", h, m, s) end
    return format("%d:%02d", m, s)
end

-- GetMoney regnes ikke som secret på Forever, men er den det likevel,
-- slutter vi å oppdatere gull i stedet for å krasje.
local secretWarned = false
local function getMoney()
    local m = GetMoney()
    if issecretvalue and issecretvalue(m) then
        if not secretWarned then
            secretWarned = true
            print(PREFIX .. "|cffff4040GetMoney() er en secret value her - gull trackes ikke.|r")
        end
        return nil
    end
    return m
end

local function perMin(total, dur) return total / max(dur or 0, 1) * 60 end
local function perHour(total, dur) return total / max(dur or 0, 1) * 3600 end

------------------------------------------------------------------------
-- Auctionator
------------------------------------------------------------------------
local function auctionatorAPI()
    return Auctionator and Auctionator.API and Auctionator.API.v1
end

local function ahActive()
    return DB.settings.useAH and auctionatorAPI() ~= nil
end

local function ahPrice(link, itemID)
    local api = auctionatorAPI()
    if not api then return nil end
    local ok, p
    if link and api.GetAuctionPriceByItemLink then
        ok, p = pcall(api.GetAuctionPriceByItemLink, ADDON, link)
        if ok and p then return p end
    end
    if api.GetAuctionPriceByItemID and itemID then
        ok, p = pcall(api.GetAuctionPriceByItemID, ADDON, itemID)
        if ok and p then return p end
    end
    return nil
end

------------------------------------------------------------------------
-- Loot-verdi: teller items i bagene og det du har på deg, og regner
-- endring * pris. Selger du til vendor/AH inne i instancen går items ned
-- og gull opp, så det blir ikke dobbelt. Tar du på deg et item du lootet,
-- flytter det bare fra bag til utstyr og gir 0 i endring.
--
-- Nøkkel = item-strengen ("item:id:enchant:...") uten linkLevel og
-- specializationID, så spec-bytte eller level ikke endrer nøkkelen.
-- Gear med ulike suffixes/enchants får fortsatt ulike nøkler.
--
-- Bundet/ubundet huskes fra første gang et item ble sett i runen/økten
-- (t.bound[key]), så en BoE du tar på deg beholder AH-prisen.
------------------------------------------------------------------------
local LEGACY_BOUND = "#b" -- v2.0 la dette på slutten av nøkkelen
local FIELD_LINKLEVEL, FIELD_SPEC = 9, 10
local linkFor = {} -- nøkkel -> siste hyperlink vi så (for Auctionator)

local function itemKey(link)
    local s = link:match("item:[%-%d:]*")
    if not s then return link end
    local f = {}
    for v in (s:sub(6) .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
    if #f >= FIELD_LINKLEVEL then f[FIELD_LINKLEVEL] = "" end
    if #f >= FIELD_SPEC then f[FIELD_SPEC] = "" end
    return "item:" .. table.concat(f, ":")
end

local function addItem(t, bound, link, n, isBound)
    local key = itemKey(link)
    linkFor[key] = link
    t[key] = (t[key] or 0) + n
    -- Ett ubundet eksemplar er nok til at nøkkelen regnes som omsettelig.
    if bound[key] == nil or not isBound then bound[key] = isBound and true or false end
end

-- Returnerer counts { [key] = antall } og bound { [key] = true/false }.
-- bagsOnly = true: bare innholdet i bagene (brukes ved migrering).
local function itemCounts(bagsOnly)
    local t, bound = {}, {}
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, lastBag do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.hyperlink then
                addItem(t, bound, info.hyperlink, info.stackCount or 1, info.isBound)
            end
        end
        -- Selve bagen (bag 0 er ryggsekken og har ingen slot).
        if not bagsOnly and bag > 0 and C_Container.ContainerIDToInventoryID then
            local link = GetInventoryItemLink("player", C_Container.ContainerIDToInventoryID(bag))
            if link then addItem(t, bound, link, 1, true) end
        end
    end
    if not bagsOnly then
        for slot = (INVSLOT_FIRST_EQUIPPED or 1), (INVSLOT_LAST_EQUIPPED or 19) do
            local link = GetInventoryItemLink("player", slot)
            if link then addItem(t, bound, link, 1, true) end
        end
    end
    return t, bound
end

local function price(key, bound)
    local ck = bound and (key .. LEGACY_BOUND) or key
    local p = priceCache[ck]
    if p then return p end
    local itemID = tonumber(key:match("item:(%d+)"))
    local link = linkFor[key] or select(2, C_Item.GetItemInfo(key))
    local vendor = select(11, C_Item.GetItemInfo(link or key))
    local ah = (not bound and ahActive()) and ahPrice(link, itemID) or nil
    if ah then ah = floor(ah * DB.settings.ahCut) end

    if vendor == nil then
        if itemID then C_Item.RequestLoadItemDataByID(itemID) end
        return ah -- ikke cache før item-info er lastet
    end
    p = max(vendor, ah or 0)
    priceCache[ck] = p
    return p
end

-- Gjør om base fra v2.0 (full hyperlink + "#b", uten utstyr) til nye nøkler.
-- Utstyret du har på deg nå legges til i base, så det ikke telles som loot.
local function migrateTracked(t)
    if not t or t.bound then return end
    local base, bound = {}, {}
    for oldKey, n in pairs(t.base or {}) do
        local isBound = oldKey:sub(-#LEGACY_BOUND) == LEGACY_BOUND
        local link = isBound and oldKey:sub(1, -#LEGACY_BOUND - 1) or oldKey
        addItem(base, bound, link, n, isBound)
    end
    local all, allBound = itemCounts()
    local bags = itemCounts(true)
    for key, n in pairs(all) do
        local equipped = n - (bags[key] or 0)
        if equipped > 0 then
            base[key] = (base[key] or 0) + equipped
            if bound[key] == nil then bound[key] = allBound[key] end
        end
    end
    t.base, t.bound = base, bound
end

local function itemDelta(t)
    local counts, nowBound = itemCounts()
    local base, bound, v = t.base, t.bound, 0
    for key, n in pairs(counts) do
        if bound[key] == nil then bound[key] = nowBound[key] end
        local d = n - (base[key] or 0)
        if d ~= 0 then
            local p = price(key, bound[key])
            if p then v = v + d * p end
        end
    end
    for key, n in pairs(base) do
        if not counts[key] then
            local p = price(key, bound[key])
            if p then v = v - n * p end
        end
    end
    return v
end

------------------------------------------------------------------------
-- Statistikk
------------------------------------------------------------------------
local function runStats(key)
    local s = { n = 0, total = 0, dur = 0, best = 0 }
    for _, r in ipairs(DB.runs) do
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

local function sessionStats(key)
    local s = { n = 0, total = 0, dur = 0, best = 0, runs = 0 }
    for _, o in ipairs(DB.sessions) do
        if not key or o.key == key then
            local t = o.gold + o.items
            s.n, s.total, s.dur, s.runs = s.n + 1, s.total + t, s.dur + o.dur, s.runs + o.runs
            s.best = max(s.best, perHour(t, o.dur))
        end
    end
    s.gph = s.dur > 0 and perHour(s.total, s.dur) or 0
    return s
end

------------------------------------------------------------------------
-- Runs og økter
------------------------------------------------------------------------
local function refresh(force)
    local dirty = force or itemsDirty
    for _, t in ipairs({ cur or false, sess or false }) do
        if t then
            local m = getMoney()
            if m then t.gold = m - t.startMoney end
            if dirty then t.items = itemDelta(t) end
            t.lastSeen = now()
        end
    end
    if dirty and (cur or sess) then itemsDirty = false end
end

local function pctText(new, old)
    if not old or old == 0 then return "" end
    local pct = (new / old - 1) * 100
    return format(" (%s%+.0f%%|r)", pct >= 0 and "|cff00ff00" or "|cffff4040", pct)
end

local function startSession(name, diff, key)
    DB.session = {
        key = key, name = name, diff = diff,
        startTime = now(), startMoney = getMoney() or 0,
        gold = 0, items = 0, runs = 0, lastSeen = now(),
    }
    sess = DB.session
    sess.base, sess.bound = itemCounts()
    print(PREFIX .. format("|cff80c0ffNy økt i %s (%s).|r", name, diff))
end

-- useSnapshot: avslutt ved tidspunktet du sist gikk ut av instancen,
-- så ventetiden før timeout ikke trekker ned snittet.
local function finishSession(useSnapshot)
    if not sess then return end
    local endT, gold, items
    if useSnapshot and sess.exitTime then
        endT, gold, items = sess.exitTime, sess.exitGold, sess.exitItems
    else
        refresh(true)
        endT, gold, items = now(), sess.gold, sess.items
    end
    local dur = endT - sess.startTime
    if sess.runs > 0 and dur >= DB.settings.minDuration then
        local prev = sessionStats(sess.key)
        table.insert(DB.sessions, {
            key = sess.key, name = sess.name, diff = sess.diff,
            date = sess.startTime, dur = dur, gold = gold, items = items, runs = sess.runs,
        })
        local gph = perHour(gold + items, dur)
        print(PREFIX .. format("|cff80c0ffØkt ferdig i %s:|r %d runs, %s på %s = |cffffffff%s/time|r%s",
            sess.name, sess.runs, money(gold + items), fmtTime(dur), money(gph),
            pctText(gph, prev.n > 0 and prev.gph)))
        if prev.n > 0 and gph > prev.best then
            print(PREFIX .. "|cff00ff00Ny rekord-økt i denne dungeonen!|r")
        end
    end
    DB.session, sess = nil, nil
end

local function startRun(name, diff, key)
    if sess and sess.key ~= key then finishSession(true) end -- ny dungeon = ny økt
    if not sess then startSession(name, diff, key) end
    sess.exitTime = nil
    wipe(priceCache) -- plukk opp nye AH-priser
    DB.current = {
        key = key, name = name, diff = diff,
        startTime = now(), startMoney = getMoney() or 0,
        gold = 0, items = 0, lastSeen = now(),
    }
    cur = DB.current
    cur.base, cur.bound = itemCounts()
    print(PREFIX .. format("Run %d startet: |cffffffff%s|r (%s)", sess.runs + 1, name, diff))
end

local function finishRun(stale)
    if not cur then return end
    if not stale then refresh(true) end
    local endT = stale and (cur.lastSeen or cur.startTime) or now()
    local dur = endT - cur.startTime
    local total = cur.gold + cur.items

    if dur >= DB.settings.minDuration then
        local prev = runStats(cur.key)
        table.insert(DB.runs, {
            key = cur.key, name = cur.name, diff = cur.diff,
            date = cur.startTime, dur = dur, gold = cur.gold, items = cur.items,
        })
        DB.lastKey = cur.key
        if sess then sess.runs = sess.runs + 1 end

        local gpm = perMin(total, dur)
        print(PREFIX .. format("Run #%d i %s: |cffffffff%s|r (gull %s, loot %s) på %s = %s/min%s",
            prev.n + 1, cur.name, money(total), money(cur.gold), money(cur.items),
            fmtTime(dur), money(gpm), pctText(gpm, prev.n > 0 and prev.gpm)))
        if prev.n > 0 then
            print(PREFIX .. format("Snitt per run her: %s - beste: %s/min%s",
                money(prev.perRun), money(prev.best),
                gpm > prev.best and "  |cff00ff00NY REKORD!|r" or ""))
        end
    end
    if sess then
        sess.exitTime, sess.exitGold, sess.exitItems = endT, sess.gold, sess.items
    end
    DB.current, cur = nil, nil
end

local function trackedInstance()
    local inInst, iType = IsInInstance()
    if not inInst then return nil end
    if iType ~= "party" and iType ~= "raid" and iType ~= "scenario" then return nil end
    if UnitLevel("player") < DB.settings.minLevel then return nil end
    local name, _, diffID, diffName, _, _, _, instID = GetInstanceInfo()
    return name, (diffName and diffName ~= "" and diffName or "Normal"), instID .. ":" .. diffID
end

-- loggedIn = true etter innlogging eller /reload. Da var addonen borte, og
-- tiden siden lastSeen trekkes fra. Ellers er det en vanlig lasteskjerm
-- (inn/ut av instance, ghost-run), og den tiden teller som spilletid.
local function checkZone(loggedIn)
    local name, diff, key = trackedInstance()

    if sess and loggedIn then
        local sgap = max(now() - (sess.lastSeen or 0), 0)
        if sgap > DB.settings.sessionTimeout then
            -- Lenge siden sist (f.eks. logget inn neste dag): avslutt gammelt.
            if cur then finishRun(true) end
            finishSession(true)
        elseif sgap > 0 then
            sess.startTime = sess.startTime + sgap
            if sess.exitTime then sess.exitTime = sess.exitTime + sgap end
            sess.lastSeen = now()
        end
    end

    local gap = (cur and loggedIn) and max(now() - (cur.lastSeen or 0), 0) or 0
    local stale = cur and gap > DB.settings.resumeWindow

    if name then
        if cur and cur.key == key and not stale then
            -- Samme run fortsetter (reload, relog, ghost-run tilbake).
            cur.startTime = cur.startTime + gap
            cur.lastSeen = now()
        else
            if cur then finishRun(stale) end
            startRun(name, diff, key)
        end
        itemsDirty = true
    elseif cur then
        if stale then
            finishRun(true)
        elseif not UnitIsDeadOrGhost("player") then
            finishRun(false)
        end
        -- Er du død/ghost fortsetter runen til du er tilbake inne.
    end
end

------------------------------------------------------------------------
-- Live-vindu
------------------------------------------------------------------------
local BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local function makeMovable(f, savePos)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if savePos then
            local p, _, rp, x, y = self:GetPoint()
            DB.settings.pos = { p, rp, x, y }
        end
    end)
end

local function createFrame()
    frame = CreateFrame("Frame", "GoldFarmTrackerFrame", UIParent, "BackdropTemplate")
    frame:SetBackdrop(BACKDROP)
    frame:SetBackdropColor(0, 0, 0, 0.75)
    frame:SetClampedToScreen(true)
    local pos = DB.settings.pos
    if pos then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -250, -220)
    end
    makeMovable(frame, true)
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.text:SetPoint("TOPLEFT", 8, -8)
    frame.text:SetJustifyH("LEFT")
    frame.text:SetSpacing(2)
    frame:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" then GoldFarmTracker_ShowHistory() end
    end)
end

local function updateFrame()
    if not frame then return end
    if not DB.settings.show or (not cur and not sess and DB.settings.onlyInRun) then
        frame:Hide()
        return
    end
    local L = {}
    local G = "|cff999999%s|r"
    local key = (cur and cur.key) or (sess and sess.key)

    if cur then
        local dur = now() - cur.startTime
        local total = cur.gold + cur.items
        local gpm = perMin(total, dur)
        L[#L + 1] = format("|cffffd100%s|r |cff999999(%s) - run %d|r", cur.name, cur.diff, (sess and sess.runs or 0) + 1)
        L[#L + 1] = format("Tid: %s   Tjent: %s", fmtTime(dur), money(total))
        L[#L + 1] = format(G, format("gull %s + loot %s%s", money(cur.gold), money(cur.items), ahActive() and " (AH)" or " (vendor)"))
        L[#L + 1] = format("Denne run: %s/min  -  %s/time", money(gpm), money(gpm * 60))
    elseif sess then
        L[#L + 1] = format("|cffffd100%s|r |cff999999(%s) - mellom runs|r", sess.name, sess.diff)
        if sess.exitTime then
            local left = DB.settings.sessionTimeout - (now() - sess.exitTime)
            L[#L + 1] = format(G, "Økten avsluttes om " .. fmtTime(max(left, 0)) .. " uten ny run")
        end
    else
        L[#L + 1] = "|cffffd100Gold Farm Tracker|r - ingen aktiv run"
    end

    if key then
        local rs = runStats(key)
        if rs.n > 0 then
            L[#L + 1] = format("Her: %s per run (%d runs) - beste %s/min", money(rs.perRun), rs.n, money(rs.best))
        end
    end
    if sess then
        local sdur = now() - sess.startTime
        local st = sess.gold + sess.items
        L[#L + 1] = format("|cff80c0ffØkt:|r %s - %s - |cffffffff%s/time|r (%d runs)",
            fmtTime(sdur), money(st), money(perHour(st, sdur)), sess.runs)
    end
    if key then
        local ss = sessionStats(key)
        if ss.n > 0 then
            L[#L + 1] = format(G, format("Økt-snitt her: %s/time over %d økter", money(ss.gph), ss.n))
        end
    end
    local all = sessionStats(nil)
    if all.n > 0 then
        L[#L + 1] = format(G, format("Alle dungeons: %s/time", money(all.gph)))
    end

    frame.text:SetText(table.concat(L, "\n"))
    frame:SetSize(max(220, frame.text:GetStringWidth() + 16), frame.text:GetStringHeight() + 16)
    frame:Show()
end

------------------------------------------------------------------------
-- Historikk-vindu
------------------------------------------------------------------------
local COLS = { 12, 200, 270, 370 }

local function createHist()
    hist = CreateFrame("Frame", "GoldFarmTrackerHistory", UIParent, "BackdropTemplate")
    hist:SetSize(480, 350)
    hist:SetPoint("CENTER")
    hist:SetBackdrop(BACKDROP)
    hist:SetBackdropColor(0, 0, 0, 0.9)
    hist:SetFrameStrata("DIALOG")
    makeMovable(hist, false)
    hist.title = hist:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hist.title:SetPoint("TOP", 0, -12)
    local close = CreateFrame("Button", nil, hist, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    hist.cols = {}
    for i, x in ipairs(COLS) do
        local fs = hist:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", x, -36)
        fs:SetJustifyH("LEFT")
        fs:SetWidth((COLS[i + 1] or 470) - x - 6)
        fs:SetWordWrap(false)
        hist.cols[i] = fs
    end
    hist.footer = hist:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hist.footer:SetPoint("BOTTOMLEFT", 12, 12)
    hist.footer:SetJustifyH("LEFT")
    table.insert(UISpecialFrames, "GoldFarmTrackerHistory") -- ESC lukker
    hist:Hide()
end

function GoldFarmTracker_ShowHistory(mode)
    if not hist then createHist() end
    local cols = { {}, {}, {}, {} }
    local function row(...)
        for i = 1, 4 do table.insert(cols[i], tostring((select(i, ...)) or "")) end
    end
    local H = "|cffffd100%s|r"
    local footer = ""

    if mode == "all" then
        hist.title:SetText("Alle dungeons")
        row(format(H, "Dungeon"), format(H, "Runs"), format(H, "Snitt per run"), format(H, "Per time (økt)"))
        local seen, list = {}, {}
        for _, r in ipairs(DB.runs) do
            if not seen[r.key] then
                seen[r.key] = true
                list[#list + 1] = { key = r.key, name = r.name, diff = r.diff }
            end
        end
        for _, a in ipairs(list) do
            a.rs, a.ss = runStats(a.key), sessionStats(a.key)
            a.sort = a.ss.n > 0 and a.ss.gph or perHour(a.rs.total, a.rs.dur)
        end
        table.sort(list, function(x, y) return x.sort > y.sort end)
        for i = 1, math.min(#list, 18) do
            local a = list[i]
            row(format("%s |cff999999(%s)|r", a.name, a.diff), a.rs.n, money(a.rs.perRun),
                a.ss.n > 0 and money(a.ss.gph) or ("|cff999999" .. money(perHour(a.rs.total, a.rs.dur)) .. " *|r"))
        end
        footer = "|cff999999* = bare tid inne i runs (ingen ferdig økt ennå)|r\n"
    elseif mode == "sessions" then
        hist.title:SetText("Farming-økter")
        row(format(H, "Dungeon"), format(H, "Dato"), format(H, "Tid / runs"), format(H, "Per time"))
        for i = #DB.sessions, max(1, #DB.sessions - 17), -1 do
            local o = DB.sessions[i]
            local gph = perHour(o.gold + o.items, o.dur)
            local best = sessionStats(o.key).best
            local g = money(gph)
            if gph >= best then g = "|cff00ff00*|r " .. g end
            row(format("%s |cff999999(%s)|r", o.name, o.diff), date("%d.%m %H:%M", o.date),
                format("%s / %d", fmtTime(o.dur), o.runs), g)
        end
        if #DB.sessions == 0 then row("|cff999999Ingen ferdige økter ennå.|r") end
        footer = "|cff00ff00*|r = beste økt i den dungeonen\n"
    else
        local key = (cur and cur.key) or (sess and sess.key) or DB.lastKey
        if not key then
            print(PREFIX .. "Ingen runs ennå.")
            return
        end
        local runs, rs, ss = {}, runStats(key), sessionStats(key)
        for _, r in ipairs(DB.runs) do
            if r.key == key then runs[#runs + 1] = r end
        end
        local ref = runs[#runs] or cur or sess
        hist.title:SetText(format("%s (%s)", ref.name, ref.diff))
        row(format(H, "Dato"), format(H, "Tid"), format(H, "Tjent"), format(H, "Per min"))
        for i = #runs, max(1, #runs - 17), -1 do
            local r = runs[i]
            local t = r.gold + r.items
            local gpm = perMin(t, r.dur)
            local g = money(gpm)
            if gpm >= rs.best then g = "|cff00ff00*|r " .. g end
            row(date("%d.%m %H:%M", r.date), fmtTime(r.dur), money(t), g)
        end
        if rs.n > 0 then
            footer = format("Runs: %d - snitt %s per run - %s/min - beste %s/min\n",
                rs.n, money(rs.perRun), money(rs.gpm), money(rs.best))
        end
        if ss.n > 0 then
            footer = footer .. format("Økter: %d - snitt %s/time (inkl. reset) - beste %s/time\n",
                ss.n, money(ss.gph), money(ss.best))
        end
    end

    local all = sessionStats(nil)
    hist.footer:SetText(footer .. format("Alle økter: %d - %s på %s - snitt |cffffffff%s/time|r",
        all.n, money(all.total), fmtTime(all.dur), money(all.gph)))
    for i = 1, 4 do hist.cols[i]:SetText(table.concat(cols[i], "\n")) end
    hist:Show()
end

------------------------------------------------------------------------
-- Slash-kommandoer
------------------------------------------------------------------------
-- string.lower tar bare A-Z, så store æøå (UTF-8) gjøres om for hånd.
local function lower(s)
    return (s:lower():gsub("Æ", "æ"):gsub("Ø", "ø"):gsub("Å", "å"))
end

SLASH_GOLDFARMTRACKER1 = "/gft"
SlashCmdList.GOLDFARMTRACKER = function(msg)
    local cmd, arg = lower(msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if cmd == "" then
        DB.settings.show = not DB.settings.show
        print(PREFIX .. "Vindu " .. (DB.settings.show and "på" or "av"))
    elseif cmd == "hist" or cmd == "historikk" then
        GoldFarmTracker_ShowHistory()
    elseif cmd == "alle" or cmd == "all" then
        GoldFarmTracker_ShowHistory("all")
    elseif cmd == "økt" or cmd == "okt" then
        if arg == "stopp" then
            finishRun(false)
            finishSession(false)
        else
            GoldFarmTracker_ShowHistory("sessions")
        end
    elseif cmd == "ny" then
        finishRun(false)
        checkZone()
        if not cur then print(PREFIX .. "Du er ikke i en dungeon som trackes.") end
    elseif cmd == "stopp" then
        finishRun(false)
    elseif cmd == "ah" then
        DB.settings.useAH = not DB.settings.useAH
        wipe(priceCache)
        itemsDirty = true
        if DB.settings.useAH and not auctionatorAPI() then
            print(PREFIX .. "AH-priser på, men Auctionator er ikke lastet - bruker vendorpris.")
        else
            print(PREFIX .. "Loot verdsettes med " .. (DB.settings.useAH and "Auctionator-priser" or "vendorpris"))
        end
    elseif cmd == "auto" then
        DB.settings.onlyInRun = not DB.settings.onlyInRun
        print(PREFIX .. (DB.settings.onlyInRun and "Vinduet vises bare under runs/økter." or "Vinduet vises alltid."))
    elseif cmd == "minlevel" and tonumber(arg) then
        DB.settings.minLevel = tonumber(arg)
        print(PREFIX .. "Tracker fra level " .. DB.settings.minLevel)
    elseif cmd == "timeout" and tonumber(arg) then
        DB.settings.sessionTimeout = tonumber(arg) * 60
        print(PREFIX .. format("Økter avsluttes etter %d min ute.", tonumber(arg)))
    elseif cmd == "slett" then
        if arg == "ja" then
            wipe(DB.runs)
            wipe(DB.sessions)
            DB.lastKey = nil
            print(PREFIX .. "All historikk slettet.")
        else
            print(PREFIX .. "Skriv |cffffffff/gft slett ja|r for å slette all historikk.")
        end
    else
        print(PREFIX .. "Kommandoer:")
        print("  /gft - vis/skjul vindu   /gft hist - runs i denne/siste dungeon")
        print("  /gft alle - alle dungeons rangert   /gft økt - tidligere økter")
        print("  /gft ny - avslutt og start ny run   /gft stopp - avslutt run")
        print("  /gft økt stopp - avslutt økten nå   /gft ah - AH-pris av/på")
        print("  /gft timeout N - minutter før økten avsluttes   /gft minlevel N")
        print("  /gft auto - vis vindu alltid/bare i runs   /gft slett ja")
        print("  Høyreklikk vinduet for historikk, dra for å flytte.")
    end
    updateFrame()
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_UNGHOST")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("PLAYER_LOGOUT")

ev:SetScript("OnEvent", function(_, event, arg1, ...)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        GoldFarmTrackerDB = GoldFarmTrackerDB or {}
        DB = GoldFarmTrackerDB
        DB.runs = DB.runs or {}
        DB.sessions = DB.sessions or {}
        DB.settings = DB.settings or {}
        for k, v in pairs(DEFAULTS) do
            if DB.settings[k] == nil then DB.settings[k] = v end
        end
        cur, sess = DB.current, DB.session
        migrateTracked(cur)
        migrateTracked(sess)
        createFrame()
        C_Timer.NewTicker(1, function()
            refresh(false)
            if sess and not cur and sess.exitTime
                and now() - sess.exitTime > DB.settings.sessionTimeout then
                finishSession(true)
            end
            updateFrame()
        end)
        return
    end
    if not DB then return end

    if event == "PLAYER_ENTERING_WORLD" then
        local isLogin, isReload = arg1, ...
        checkZone(isLogin or isReload)
    elseif event == "PLAYER_UNGHOST" then
        -- Gjenopplivet utenfor instancen (f.eks. spirit healer): runen er over.
        if cur and not IsInInstance() then finishRun(false) end
    elseif event == "BAG_UPDATE_DELAYED" or event == "GET_ITEM_INFO_RECEIVED" then
        itemsDirty = true
    elseif event == "PLAYER_LOGOUT" then
        if cur or sess then refresh(true) end
    end
    updateFrame()
end)
