-- Pris per item: Auctionator (AH × ahCut, minst vendorpris) eller vendorpris.
-- Auctionator brukes bare via det offentlige API-et Auctionator.API.v1.
local _, ns = ...
local floor, max = math.floor, math.max

local Pricing = {}
ns.Pricing = Pricing

local cache = {}

local function api()
    return Auctionator and Auctionator.API and Auctionator.API.v1
end

function Pricing.hasAuctionator() return api() ~= nil end

function Pricing.ahActive()
    return ns.db.settings.useAH and api() ~= nil
end

local function ahPrice(link, itemID)
    local a = api()
    if not a then return nil end
    local ok, p
    if link and a.GetAuctionPriceByItemLink then
        ok, p = pcall(a.GetAuctionPriceByItemLink, ns.ADDON, link)
        if ok and type(p) == "number" then return p end
    end
    if itemID and a.GetAuctionPriceByItemID then
        ok, p = pcall(a.GetAuctionPriceByItemID, ns.ADDON, itemID)
        if ok and type(p) == "number" then return p end
    end
    return nil
end

-- key = normalisert item-streng (se Bags.lua), link = hyperlink hvis kjent.
function Pricing.price(key, bound, link)
    local ck = bound and (key .. "#b") or key
    local p = cache[ck]
    if p then return p end
    local itemID = tonumber(key:match("item:(%d+)"))
    link = link or select(2, C_Item.GetItemInfo(key))
    local vendor = select(11, C_Item.GetItemInfo(link or key))
    local ah = (not bound and Pricing.ahActive()) and ahPrice(link, itemID) or nil
    if ah then ah = floor(ah * ns.db.settings.ahCut) end

    if vendor == nil then
        if itemID then C_Item.RequestLoadItemDataByID(itemID) end
        return ah -- ikke cache før item-info er lastet
    end
    p = max(vendor, ah or 0)
    cache[ck] = p
    return p
end

function Pricing.clear()
    wipe(cache)
    ns.state.itemsDirty = true
end

-- Tøm cachen når Auctionator er ferdig med en ny scan. Returnerer true hvis
-- callbacken ble registrert (finnes ikke i alle Auctionator-varianter).
function Pricing.registerScanCallback()
    local a = api()
    if not (a and a.RegisterForDBUpdate) then return false end
    local ok = pcall(a.RegisterForDBUpdate, ns.ADDON, Pricing.clear)
    return ok
end
