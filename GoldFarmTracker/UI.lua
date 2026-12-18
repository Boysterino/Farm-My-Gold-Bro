-- Live-vindu og historikkvindu.
local _, ns = ...
local L = ns.L
local format, max, min = string.format, math.max, math.min
local money, fmtTime, fmtDate = ns.money, ns.fmtTime, ns.fmtDate
local perMin, perHour, now = ns.perMin, ns.perHour, ns.now
local T = ns.Tracking

local UI = {}
ns.UI = UI

local GREY = "|cff999999%s|r"
local HEAD = "|cffffd100%s|r"
local GREEN_STAR = "|cff00ff00*|r "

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
            ns.db.settings.pos = { p, rp, x, y }
        end
    end)
end

local function dungeonName(name, diff) return format("%s " .. GREY, name, "(" .. diff .. ")") end

------------------------------------------------------------------------
-- Live-vindu
------------------------------------------------------------------------
local frame

function UI.createFrame()
    frame = CreateFrame("Frame", "GoldFarmTrackerFrame", UIParent, "BackdropTemplate")
    frame:SetBackdrop(BACKDROP)
    frame:SetBackdropColor(0, 0, 0, 0.75)
    frame:SetClampedToScreen(true)
    local pos = ns.db.settings.pos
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
        if btn == "RightButton" then UI.ShowHistory() end
    end)
end

function UI.update()
    if not frame then return end
    local db = ns.db
    local cur, sess = db.current, db.session
    if not db.settings.show or (not cur and not sess and db.settings.onlyInRun) then
        frame:Hide()
        return
    end
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    local key = (cur and cur.key) or (sess and sess.seg and sess.seg.key)

    if cur then
        local dur = now() - cur.startTime
        local total = cur.gold + cur.items
        local gpm = perMin(total, dur)
        add(format(HEAD .. " " .. GREY, cur.name,
            format("(%s) - " .. L["run %d"], cur.diff, (sess and sess.runs or 0) + 1)))
        add(format(L["Time: %s   Earned: %s"], fmtTime(dur), money(total)))
        add(format(GREY, format(L["gold %s + loot %s"], money(cur.gold), money(cur.items))
            .. (ns.Pricing.ahActive() and " (AH)" or " (vendor)")))
        add(format(L["This run: %s/min  -  %s/hour"], money(gpm), money(gpm * 60)))
    elseif sess then
        local seg = sess.seg
        if seg then
            add(format(HEAD .. " " .. GREY, seg.name, format("(%s) - %s", seg.diff, L["between runs"])))
        else
            add(format(HEAD, L["Farm session"]) .. " " .. format(GREY, L["between runs"]))
        end
        if sess.exitTime then
            local left = db.settings.sessionTimeout - (now() - sess.exitTime)
            add(format(GREY, format(L["Session ends in %s without a new run"], fmtTime(max(left, 0)))))
        end
    else
        add(format(HEAD, "Gold Farm Tracker") .. " - " .. L["no active run"])
    end

    if key then
        local rs = T.runStats(key)
        if rs.n > 0 then
            add(format(L["Here: %s per run (%d runs) - best %s/min"], money(rs.perRun), rs.n, money(rs.best)))
        end
    end
    if sess then
        local sdur = now() - sess.startTime
        local st = sess.gold + sess.items
        local nd = #sess.order + ((sess.seg and not sess.dungeons[sess.seg.key]) and 1 or 0)
        add(format("|cff80c0ff%s:|r %s - %s - |cffffffff%s/%s|r " .. GREY, L["Session"],
            fmtTime(sdur), money(st), money(perHour(st, sdur)), L["hour"],
            format(L["(%d runs, %d dungeons)"], sess.runs, nd)))
    end
    if key then
        local ds = T.dungeonStats(key)
        if ds.n > 0 then
            add(format(GREY, format(L["This dungeon: %s/hour over %d sessions"], money(ds.gph), ds.n)))
        end
    end
    local all = T.sessionStats()
    if all.n > 0 then
        add(format(GREY, format(L["All sessions: %s/hour"], money(all.gph))))
    end

    frame.text:SetText(table.concat(lines, "\n"))
    frame:SetSize(max(220, frame.text:GetStringWidth() + 16), frame.text:GetStringHeight() + 16)
    frame:Show()
end

------------------------------------------------------------------------
-- Historikk-vindu
------------------------------------------------------------------------
local hist
local ROWS, ROW_H, WIDTH = 20, 14, 540
local COLS = { 12, 240, 320, 420 }
local TOP_RUNS, TOP_ITEMS = 3, 5

local function createRow(i)
    local row = CreateFrame("Button", nil, hist)
    row:SetSize(WIDTH - 24, ROW_H)
    row:SetPoint("TOPLEFT", 0, -60 - (i - 1) * ROW_H)
    row.cells = {}
    for c, x in ipairs(COLS) do
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", x, 0)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        row.cells[c] = fs
    end
    row:SetScript("OnClick", function(self) if self.onClick then self.onClick() end end)
    row:SetScript("OnEnter", function(self)
        if self.link and self.link:find("|H", 1, true) then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(self.link)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local MODES = {
    { "dungeon", L["Dungeon"] }, { "all", L["All dungeons"] },
    { "sessions", L["Sessions"] }, { "top", L["Top 3"] },
}

local function createHist()
    hist = CreateFrame("Frame", "GoldFarmTrackerHistory", UIParent, "BackdropTemplate")
    hist:SetSize(WIDTH, 120 + ROWS * ROW_H)
    hist:SetPoint("CENTER")
    hist:SetBackdrop(BACKDROP)
    hist:SetBackdropColor(0, 0, 0, 0.9)
    hist:SetFrameStrata("DIALOG")
    makeMovable(hist, false)
    hist.title = hist:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hist.title:SetPoint("TOP", 0, -12)
    local close = CreateFrame("Button", nil, hist, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    for i, m in ipairs(MODES) do
        local b = CreateFrame("Button", nil, hist, "UIPanelButtonTemplate")
        b:SetSize(110, 20)
        b:SetPoint("TOPLEFT", 12 + (i - 1) * 116, -30)
        b:SetText(m[2])
        b:SetScript("OnClick", function() UI.ShowHistory(m[1]) end)
    end
    hist.rows = {}
    for i = 1, ROWS do hist.rows[i] = createRow(i) end
    hist.footer = hist:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hist.footer:SetPoint("BOTTOMLEFT", 12, 12)
    hist.footer:SetJustifyH("LEFT")
    table.insert(UISpecialFrames, "GoldFarmTrackerHistory") -- ESC lukker
    hist:Hide()
end

-- Bygger radene for hver modus. Hver rad: { cells = {...}, wide, link, onClick }
local builders = {}

function builders.dungeon(key)
    local db = ns.db
    key = key or (db.current and db.current.key) or (db.session and db.session.seg and db.session.seg.key) or db.lastKey
    if not key then return nil, L["No runs yet."] end
    local rows, runs = {}, {}
    local rs, ds = T.runStats(key), T.dungeonStats(key)
    for _, r in ipairs(db.runs) do
        if r.key == key then runs[#runs + 1] = r end
    end
    local ref = runs[#runs] or db.current or (db.session and db.session.seg)
    rows[1] = { cells = { format(HEAD, L["Date"]), format(HEAD, L["Time"]), format(HEAD, L["Earned"]),
        format(HEAD, L["Per min"]) } }
    for i = #runs, max(1, #runs - ROWS + 2), -1 do
        local r = runs[i]
        local t = r.gold + r.items
        local gpm = perMin(t, r.dur)
        rows[#rows + 1] = { cells = { fmtDate(r.date), fmtTime(r.dur), money(t),
            (gpm >= rs.best and GREEN_STAR or "") .. money(gpm) } }
    end
    local footer = ""
    if rs.n > 0 then
        footer = format(L["Runs: %d - average %s per run - %s/min - best %s/min"],
            rs.n, money(rs.perRun), money(rs.gpm), money(rs.best)) .. "\n"
    end
    if ds.n > 0 then
        footer = footer .. format(L["In sessions: %s/hour incl. resets - best %s/hour"],
            money(ds.gph), money(ds.best)) .. "\n"
    end
    return rows, ref and format("%s (%s)", ref.name, ref.diff), footer
end

function builders.all()
    local rows = { { cells = { format(HEAD, L["Dungeon"]), format(HEAD, L["Runs"]),
        format(HEAD, L["Avg per run"]), format(HEAD, L["Per hour"]) } } }
    local list = T.dungeonList()
    for _, a in ipairs(list) do
        a.rs, a.ds = T.runStats(a.key), T.dungeonStats(a.key)
        a.sort = a.ds.n > 0 and a.ds.gph or perHour(a.rs.total, a.rs.dur)
    end
    table.sort(list, function(x, y) return x.sort > y.sort end)
    for i = 1, min(#list, ROWS - 1) do
        local a = list[i]
        rows[#rows + 1] = {
            cells = { dungeonName(a.name, a.diff), a.rs.n, money(a.rs.perRun),
                a.ds.n > 0 and money(a.ds.gph) or format(GREY, money(perHour(a.rs.total, a.rs.dur)) .. " *") },
            onClick = function() UI.ShowHistory("dungeon", a.key) end,
        }
    end
    return rows, L["All dungeons"], format(GREY, L["* = time inside runs only (no finished session yet)"]) .. "\n"
end

local function sessionLabel(o)
    local first = o.order and o.order[1] and o.dungeons[o.order[1]]
    if not first then return "-" end
    local extra = #o.order > 1 and format(" +%d", #o.order - 1) or ""
    return first.name .. extra
end

function builders.sessions()
    local db = ns.db
    local rows = { { cells = { format(HEAD, L["Date / dungeons"]), format(HEAD, L["Time"]),
        format(HEAD, L["Runs / earned"]), format(HEAD, L["Per hour"]) } } }
    local best = T.sessionStats().best
    for i = #db.sessions, max(1, #db.sessions - ROWS + 2), -1 do
        local o = db.sessions[i]
        local gph = perHour(o.gold + o.items, o.dur)
        rows[#rows + 1] = {
            cells = { fmtDate(o.date) .. "  " .. format(GREY, sessionLabel(o)), fmtTime(o.dur),
                format("%d / %s", o.runs, money(o.gold + o.items)),
                (gph >= best and GREEN_STAR or "") .. money(gph) },
            onClick = function() UI.ShowHistory("session", o.id) end,
        }
    end
    if #db.sessions == 0 then rows[2] = { wide = true, cells = { format(GREY, L["No finished sessions yet."]) } } end
    return rows, L["Farm sessions"], GREEN_STAR .. L["= best session. Click a session to see its runs."] .. "\n"
end

-- Én økt: dungeons i rekkefølge, med runsene under hver.
function builders.session(id)
    local db = ns.db
    local o
    for _, s in ipairs(db.sessions) do if s.id == id then o = s end end
    local active = not o and db.session and db.session.id == id
    if active then o = db.session end
    if not o then return nil, L["Session not found."] end

    local runs = T.sessionRuns(id)
    local groups, order = {}, {}
    for _, r in ipairs(runs) do
        if not groups[r.key] then
            groups[r.key] = { name = r.name, diff = r.diff, runs = {} }
            order[#order + 1] = r.key
        end
        table.insert(groups[r.key].runs, r)
    end
    local bestRun = 0
    for _, r in ipairs(runs) do bestRun = max(bestRun, r.gold + r.items) end

    local rows = {}
    for _, key in ipairs(order) do
        local g, d = groups[key], o.dungeons and o.dungeons[key]
        local total, n, dur = 0, #g.runs, 0
        if d then
            total, dur = d.gold + d.items, d.dur
        else
            for _, r in ipairs(g.runs) do total, dur = total + r.gold + r.items, dur + r.dur end
        end
        rows[#rows + 1] = { wide = true, cells = { format(HEAD .. " " .. GREY .. ": " .. L["%d runs, %s in %s = %s/hour"],
            g.name, "(" .. g.diff .. ")", n, money(total), fmtTime(dur), money(perHour(total, dur))) } }
        for _, r in ipairs(g.runs) do
            local t = r.gold + r.items
            rows[#rows + 1] = { cells = { "    " .. fmtDate(r.date), fmtTime(r.dur),
                (t >= bestRun and GREEN_STAR or "") .. money(t), money(perMin(t, r.dur)) .. "/min" } }
        end
    end
    if #rows == 0 then rows[1] = { wide = true, cells = { format(GREY, L["No runs saved in this session."]) } } end
    local title = format(L["Farm session %s"], fmtDate(o.date or o.startTime))
    local footer = ""
    if not active then
        footer = format(L["%d runs in %d dungeons - %s in %s = %s/hour"], o.runs, #o.order,
            money(o.gold + o.items), fmtTime(o.dur), money(perHour(o.gold + o.items, o.dur))) .. "\n"
    end
    return rows, title, footer
end

-- Topp 3 runs med de mest verdifulle itemsene i hver.
function builders.top(key)
    local rows = {}
    local list = T.topRuns(key, TOP_RUNS)
    for i, r in ipairs(list) do
        local t = r.gold + r.items
        rows[#rows + 1] = { wide = true, cells = { format("|cffffd100#%d|r %s - %s: |cffffffff%s|r " .. GREY, i,
            dungeonName(r.name, r.diff), fmtDate(r.date), money(t),
            format(L["in %s (%s/min, gold %s)"], fmtTime(r.dur), money(perMin(t, r.dur)), money(r.gold))) } }
        if r.loot and #r.loot > 0 then
            for j = 1, min(#r.loot, TOP_ITEMS) do
                local it = r.loot[j]
                rows[#rows + 1] = { link = it.link, cells = { "    " .. it.link .. (it.n > 1 and (" x" .. it.n) or ""),
                    "", "", money(it.value) } }
            end
        else
            rows[#rows + 1] = { wide = true, cells = { "    " .. format(GREY, L["(no item log - recorded before v3.0)"]) } }
        end
    end
    if #rows == 0 then rows[1] = { wide = true, cells = { format(GREY, L["No runs yet."]) } } end
    local title = L["Top 3 runs - all dungeons"]
    if key and list[1] then title = format(L["Top 3 runs - %s"], list[1].name) end
    return rows, title, format(GREY, L["Hover an item to see its tooltip."]) .. "\n"
end

function UI.ShowHistory(mode, arg)
    mode = mode or "dungeon"
    if not hist then createHist() end
    local rows, title, footer = builders[mode](arg)
    if not rows then
        ns.print(title)
        return
    end
    hist.mode, hist.arg = mode, arg
    hist.title:SetText(title or "")
    for i = 1, ROWS do
        local row, data = hist.rows[i], rows[i]
        row.onClick, row.link = data and data.onClick, data and data.link
        for c = 1, #COLS do
            local cell = row.cells[c]
            cell:SetText(data and data.cells[c] and tostring(data.cells[c]) or "")
            if c == 1 then
                cell:SetWidth((data and data.wide) and (WIDTH - 30) or (COLS[2] - COLS[1] - 6))
            else
                cell:SetWidth((COLS[c + 1] or WIDTH - 10) - COLS[c] - 6)
            end
        end
    end
    local all = T.sessionStats()
    hist.footer:SetText((footer or "") .. format(L["All sessions: %d - %s in %s - average |cffffffff%s/hour|r"],
        all.n, money(all.total), fmtTime(all.dur), money(all.gph)))
    hist:Show()
end
