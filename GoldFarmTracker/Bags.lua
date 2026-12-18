-- Loot-verdi: teller items i bagene og det du har på deg, og regner
-- endring * pris. Selger du til vendor/AH inne i instancen går items ned
-- og gull opp, så det blir ikke dobbelt. Tar du på deg et item du lootet,
-- flytter det bare fra bag til utstyr og gir 0 i endring.
--
-- Nøkkel = item-strengen ("item:id:enchant:...") uten linkLevel og
-- specializationID, så spec-bytte eller level ikke endrer nøkkelen.
--
-- Bundet/ubundet huskes fra første gang et item ble sett i runen/økten
-- (t.bound[key]), så en BoE du tar på deg beholder AH-prisen.
--
-- t.peak[key] = høyeste antall over base i løpet av runen. Brukes til
-- loot-loggen, så items du solgte midt i runen fortsatt vises.
local _, ns = ...

local Bags = {}
ns.Bags = Bags

local LEGACY_BOUND = "#b" -- v2.0 la dette på slutten av nøkkelen
local FIELD_LINKLEVEL, FIELD_SPEC = 9, 10
local linkFor = {} -- nøkkel -> siste hyperlink vi så

function Bags.itemKey(link)
    local s = link:match("item:[%-%d:]*")
    if not s then return link end
    local f = {}
    for v in (s:sub(6) .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
    if #f >= FIELD_LINKLEVEL then f[FIELD_LINKLEVEL] = "" end
    if #f >= FIELD_SPEC then f[FIELD_SPEC] = "" end
    return "item:" .. table.concat(f, ":")
end

function Bags.linkFor(key) return linkFor[key] end

local function addItem(t, bound, link, n, isBound)
    local key = Bags.itemKey(link)
    linkFor[key] = link
    t[key] = (t[key] or 0) + n
    -- Ett ubundet eksemplar er nok til at nøkkelen regnes som omsettelig.
    if bound[key] == nil or not isBound then bound[key] = isBound and true or false end
end

-- Returnerer counts { [key] = antall } og bound { [key] = true/false }.
-- bagsOnly = true: bare innholdet i bagene (brukes ved migrering).
function Bags.counts(bagsOnly)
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
    return ns.Pricing.price(key, bound, linkFor[key])
end

-- Endring i loot-verdi siden t.base. trackPeak = true for runs (loot-logg).
function Bags.delta(t, trackPeak)
    local counts, nowBound = Bags.counts()
    local base, bound, v = t.base, t.bound, 0
    if trackPeak then t.peak = t.peak or {} end
    for key, n in pairs(counts) do
        if bound[key] == nil then bound[key] = nowBound[key] end
        local d = n - (base[key] or 0)
        if trackPeak and d > (t.peak[key] or 0) then t.peak[key] = d end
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

-- Loot-logg for en run: { { link, n, value }, ... }, mest verdifulle først.
function Bags.lootList(t, limit)
    local list = {}
    for key, n in pairs(t.peak or {}) do
        local p = price(key, t.bound[key]) or 0
        if n > 0 and p > 0 then
            local link = linkFor[key] or select(2, C_Item.GetItemInfo(key)) or key
            list[#list + 1] = { link = link, n = n, value = n * p }
        end
    end
    table.sort(list, function(a, b) return a.value > b.value end)
    for i = #list, (limit or #list) + 1, -1 do list[i] = nil end
    return list
end

-- Gjør om base fra v2.0 (full hyperlink + "#b", uten utstyr) til nye nøkler.
-- Utstyret du har på deg nå legges til i base, så det ikke telles som loot.
function Bags.migrate(t)
    if not t or t.bound then return end
    local base, bound = {}, {}
    for oldKey, n in pairs(t.base or {}) do
        local isBound = oldKey:sub(-#LEGACY_BOUND) == LEGACY_BOUND
        local link = isBound and oldKey:sub(1, -#LEGACY_BOUND - 1) or oldKey
        addItem(base, bound, link, n, isBound)
    end
    local all, allBound = Bags.counts()
    local bags = Bags.counts(true)
    for key, n in pairs(all) do
        local equipped = n - (bags[key] or 0)
        if equipped > 0 then
            base[key] = (base[key] or 0) + equipped
            if bound[key] == nil then bound[key] = allBound[key] end
        end
    end
    t.base, t.bound = base, bound
end
