-- Hjelpefunksjoner og innstillinger som deles av alle filene.
local ADDON, ns = ...
local L = ns.L
local format, floor, max, abs = string.format, math.floor, math.max, math.abs

ns.ADDON = ADDON
ns.PREFIX = "|cffffd100[GFT]|r "
ns.DB_VERSION = 3

ns.DEFAULTS = {
    minLevel       = 60,   -- tracker bare level 60-karakterer
    minDuration    = 30,   -- runs/økter kortere enn dette (sek) lagres ikke
    resumeWindow   = 600,  -- /reload eller relog innen 10 min fortsetter samme run
    sessionTimeout = 1200, -- økten avsluttes etter 20 min utenfor alle dungeons
    useAH          = true, -- bruk Auctionator-priser når tilgjengelig
    ahCut          = 0.95, -- AH tar 5 %
    show           = true,
    onlyInRun      = true, -- skjul vinduet når ingen run/økt er aktiv
    lootPerRun     = 25,   -- maks antall items som lagres i loot-loggen per run
}

-- Delt tilstand som ikke lagres.
ns.state = { itemsDirty = true }

function ns.now() return time() end

function ns.print(msg) print(ns.PREFIX .. msg) end

function ns.money(c)
    c = floor((c or 0) + 0.5)
    local sign = c < 0 and "-" or ""
    c = abs(c)
    local g, s = floor(c / 10000), floor((c % 10000) / 100)
    if g >= 100 then
        return sign .. BreakUpLargeNumbers(g) .. "|cffffd700g|r"
    end
    return format("%s%d|cffffd700g|r %d|cffc7c7cfs|r", sign, g, s)
end

function ns.fmtTime(sec)
    sec = floor(sec or 0)
    local h, m, s = floor(sec / 3600), floor((sec % 3600) / 60), sec % 60
    if h > 0 then return format("%d:%02d:%02d", h, m, s) end
    return format("%d:%02d", m, s)
end

function ns.fmtDate(t) return date("%d.%m %H:%M", t) end

function ns.perMin(total, dur) return total / max(dur or 0, 1) * 60 end
function ns.perHour(total, dur) return total / max(dur or 0, 1) * 3600 end

-- string.lower tar bare A-Z, så store æøå (UTF-8) gjøres om for hånd.
function ns.lower(s)
    return (s:lower():gsub("Æ", "æ"):gsub("Ø", "ø"):gsub("Å", "å"))
end

-- GetMoney regnes ikke som secret på Forever, men er den det likevel,
-- slutter vi å oppdatere gull i stedet for å krasje.
local secretWarned = false
function ns.getMoney()
    local m = GetMoney()
    if issecretvalue and issecretvalue(m) then
        if not secretWarned then
            secretWarned = true
            ns.print("|cffff4040" .. L["GetMoney() is a secret value here - gold is not tracked."] .. "|r")
        end
        return nil
    end
    return m
end

function ns.pctText(new, old)
    if not old or old == 0 then return "" end
    local pct = (new / old - 1) * 100
    return format(" (%s%+.0f%%|r)", pct >= 0 and "|cff00ff00" or "|cffff4040", pct)
end
