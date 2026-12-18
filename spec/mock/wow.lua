-- Enkel mock av WoW-API-et som GoldFarmTracker bruker.
-- Bruk:
--   local M = require("spec.mock.wow").new()
--   M:load()                         -- laster addonen og fyrer ADDON_LOADED
--   M:enterInstance("Stratholme", 329, 1)
--   M:fire("PLAYER_ENTERING_WORLD", false, false)
--   M:advance(60)                    -- 60 sek, ticker kjøres hvert sekund

local Mock = {}
Mock.__index = Mock

local ADDON = "GoldFarmTracker"
local TOC = "GoldFarmTracker/GoldFarmTracker.toc"

-- Frame-mock: alle ukjente metoder er no-op som returnerer 0.
local function newFrame(mock)
    local f = { scripts = {}, events = {} }
    local noop = function() return 0 end
    setmetatable(f, {
        __index = function(_, k)
            if k == "CreateFontString" or k == "CreateTexture" then
                return function() return newFrame(mock) end
            end
            return noop
        end,
    })
    f.SetScript = function(self, name, fn) self.scripts[name] = fn end
    f.RegisterEvent = function(self, event) self.events[event] = true end
    f.GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end
    mock.frames[#mock.frames + 1] = f
    return f
end

function Mock.new()
    local m = setmetatable({}, Mock)
    m.now = 1700000000
    m.money = 0
    m.level = 60
    m.dead = false
    m.inInstance, m.instType = false, "none"
    m.inst = nil                 -- { name, instID, diffID, diffName }
    m.bags = { [0] = {} }        -- [bag][slot] = ContainerItemInfo
    m.bagSize = { [0] = 16, 16, 16, 16, 16 }
    m.equipped = {}              -- [inventorySlot] = hyperlink
    m.items = {}                 -- [itemID] = { name, sellPrice }
    m.ah = nil                   -- nil = ingen Auctionator, ellers [itemID] = pris
    m.printed = {}
    m.frames = {}
    m.tickers = {}
    m.spec = 0
    return m
end

-- Lager en hyperlink. Felt 9 og 10 er linkLevel og specializationID.
function Mock:link(itemID, opts)
    opts = opts or {}
    local info = self.items[itemID] or { name = "Item" .. itemID }
    local str = string.format("item:%d:%s:::::%s:%s:%d:%d:0:0:0",
        itemID, opts.enchant or "", opts.suffix or "", opts.unique or "",
        opts.linkLevel or self.level, opts.spec or self.spec)
    return string.format("|cffffffff|H%s|h[%s]|h|r", str, info.name)
end

function Mock:defineItem(itemID, sellPrice, name)
    self.items[itemID] = { name = name or ("Item" .. itemID), sellPrice = sellPrice }
end

function Mock:putItem(bag, slot, itemID, count, opts)
    opts = opts or {}
    self.bags[bag] = self.bags[bag] or {}
    self.bags[bag][slot] = {
        hyperlink = self:link(itemID, opts), stackCount = count or 1,
        isBound = opts.bound or false, itemID = itemID,
    }
end

function Mock:removeItem(bag, slot)
    self.bags[bag][slot] = nil
end

-- Flytter et item fra bag til utstyr (utstyrte items er alltid bundet).
function Mock:equipFromBag(bag, slot, invSlot)
    local info = self.bags[bag][slot]
    self.bags[bag][slot] = nil
    self.equipped[invSlot] = info.hyperlink
end

-- Lager nye linker for alt med ny spec (som spillet gjør ved spec-bytte).
function Mock:changeSpec(spec)
    self.spec = spec
    local function relink(link) return (link:gsub("(item:[^|]*)", function(s)
        local f = {}
        for v in (s:sub(6) .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
        f[10] = tostring(spec)
        return "item:" .. table.concat(f, ":")
    end)) end
    for _, bag in pairs(self.bags) do
        for _, info in pairs(bag) do info.hyperlink = relink(info.hyperlink) end
    end
    for k, link in pairs(self.equipped) do self.equipped[k] = relink(link) end
end

function Mock:enterInstance(name, instID, diffID, diffName)
    self.inInstance, self.instType = true, "party"
    self.inst = { name = name, instID = instID, diffID = diffID or 1, diffName = diffName or "Normal" }
end

function Mock:leaveInstance()
    self.inInstance, self.instType, self.inst = false, "none", nil
end

function Mock:installGlobals()
    local m = self
    _G.GoldFarmTrackerDB = m.savedDB
    _G.SlashCmdList = {}
    _G.UISpecialFrames = {}
    _G.UIParent = newFrame(m)
    _G.NUM_BAG_SLOTS = 4
    _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 4
    _G.INVSLOT_FIRST_EQUIPPED, _G.INVSLOT_LAST_EQUIPPED = 1, 19
    _G.time = function() return m.now end
    _G.date = os.date
    _G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    _G.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        m.printed[#m.printed + 1] = table.concat(parts, " ")
    end
    _G.BreakUpLargeNumbers = function(n) return tostring(n) end
    _G.CreateFrame = function() return newFrame(m) end
    _G.GameTooltip = newFrame(m)
    _G.GetLocale = function() return m.locale or "enUS" end
    _G.GetMoney = function() return m.money end
    _G.issecretvalue = function(v) return m.secret ~= nil and m.secret[v] == true end
    _G.UnitLevel = function() return m.level end
    _G.UnitIsDeadOrGhost = function() return m.dead end
    _G.IsInInstance = function() return m.inInstance, m.instType end
    _G.GetInstanceInfo = function()
        local i = m.inst
        if not i then return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0 end
        return i.name, m.instType, i.diffID, i.diffName, 5, 0, false, i.instID
    end
    _G.GetInventoryItemLink = function(_, slot) return m.equipped[slot] end
    _G.C_Container = {
        GetContainerNumSlots = function(bag) return m.bagSize[bag] or 0 end,
        GetContainerItemInfo = function(bag, slot) return m.bags[bag] and m.bags[bag][slot] end,
        ContainerIDToInventoryID = function(bag) return 30 + bag end,
    }
    _G.C_Item = {
        GetItemInfo = function(link)
            local id = tonumber(tostring(link):match("item:(%d+)"))
            local info = id and m.items[id]
            if not info then return nil end
            local hl = link:find("|H", 1, true) and link or m:link(id)
            return info.name, hl, 1, 60, 60, "Armor", "Misc", 1, "", 0, info.sellPrice
        end,
        RequestLoadItemDataByID = function() end,
    }
    _G.C_Timer = {
        NewTicker = function(_, fn) m.tickers[#m.tickers + 1] = fn end,
        After = function(_, fn) fn() end,
    }
    if m.ah then
        local function byID(_, id) return m.ah[id] end
        _G.Auctionator = { API = { v1 = {
            RegisterForDBUpdate = function(_, cb) m.dbUpdateCallback = cb end,
            GetAuctionPriceByItemID = byID,
            GetAuctionPriceByItemLink = function(caller, link)
                return byID(caller, tonumber(link:match("item:(%d+)")))
            end,
        } } }
    else
        _G.Auctionator = nil
    end
end

-- Laster addonen på nytt (som ved /reload eller innlogging).
-- SavedVariables fra forrige lasting tas med.
function Mock:load()
    self.frames, self.tickers = {}, {}
    self:installGlobals()
    local ns = {}
    for line in io.lines(TOC) do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^##") then
            local path = "GoldFarmTracker/" .. line:gsub("\\", "/")
            assert(loadfile(path))(ADDON, ns)
        end
    end
    self.ns = ns
    self:fire("ADDON_LOADED", ADDON)
end

function Mock:fire(event, ...)
    for _, f in ipairs(self.frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

-- Simulerer /reload eller logout: lagrer DB og fyrer PLAYER_LOGOUT.
function Mock:logout()
    self:fire("PLAYER_LOGOUT")
    self.savedDB = _G.GoldFarmTrackerDB
end

-- Går fram i tid og kjører tickeren én gang per sekund.
function Mock:advance(sec, noTick)
    for _ = 1, sec do
        self.now = self.now + 1
        if not noTick then
            for _, fn in ipairs(self.tickers) do fn() end
        end
    end
end

function Mock.db() return _G.GoldFarmTrackerDB end

function Mock.slash(_, msg) _G.SlashCmdList.GOLDFARMTRACKER(msg) end

-- Hjelpere for vanlige forløp.
function Mock:zoneIn(name, instID, diffID)
    self:enterInstance(name, instID, diffID)
    self:fire("PLAYER_ENTERING_WORLD", false, false)
end

function Mock:zoneOut()
    self:leaveInstance()
    self:fire("PLAYER_ENTERING_WORLD", false, false)
end

function Mock:bagsChanged()
    self:fire("BAG_UPDATE_DELAYED")
end

return Mock
