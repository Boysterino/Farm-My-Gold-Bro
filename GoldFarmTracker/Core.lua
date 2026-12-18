-- Oppstart og events.
local ADDON, ns = ...
local T, UI = ns.Tracking, ns.UI

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_UNGHOST")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("PLAYER_LOGOUT")

local function onLoaded()
    GoldFarmTrackerDB = GoldFarmTrackerDB or {}
    ns.db = GoldFarmTrackerDB
    T.migrate(ns.db)
    UI.createFrame()
    if ns.Pricing.registerScanCallback() then
        ns.state.scanCallback = true
    end
    C_Timer.NewTicker(1, function()
        T.tick()
        UI.update()
    end)
end

ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then onLoaded() end
        return
    end
    if not ns.db then return end

    if event == "PLAYER_ENTERING_WORLD" then
        -- arg1 = isInitialLogin, arg2 = isReloadingUi
        T.checkZone(arg1 or arg2)
    elseif event == "PLAYER_UNGHOST" then
        -- Gjenopplivet utenfor instancen (f.eks. spirit healer): runen er over.
        if ns.db.current and not IsInInstance() then T.finishRun(false) end
    elseif event == "BAG_UPDATE_DELAYED" or event == "GET_ITEM_INFO_RECEIVED"
        or event == "PLAYER_EQUIPMENT_CHANGED" then
        ns.state.itemsDirty = true
    elseif event == "PLAYER_LOGOUT" then
        if ns.db.current or ns.db.session then T.refresh(true) end
    end
    UI.update()
end)
