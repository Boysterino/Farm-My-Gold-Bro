-- luacheck config for GoldFarmTracker (WoW: Forever, Interface 16001, Lua 5.1)
std = "lua51"
max_line_length = 140
codes = true

exclude_files = { ".luarocks", "lua_modules" }

-- Globals the addon is allowed to define/modify.
globals = {
    "GoldFarmTrackerDB",
    "SLASH_GOLDFARMTRACKER1",
    "SlashCmdList",
    "UISpecialFrames",
}

-- WoW API the addon reads.
read_globals = {
    -- Lua extensions in the WoW client
    "wipe", "date", "time", "strsplit", "strtrim", "tinsert", "tremove",
    "issecretvalue", "canaccessvalue",
    -- Frames / UI
    "CreateFrame", "UIParent", "BreakUpLargeNumbers", "GameTooltip", "GetLocale",
    -- Units / instances / money
    "GetMoney", "GetInstanceInfo", "IsInInstance", "UnitLevel", "UnitIsDeadOrGhost", "GetInventoryItemLink",
    -- Namespaced APIs
    "C_Container", "C_Item", "C_Timer",
    -- Constants
    "NUM_BAG_SLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS", "INVSLOT_FIRST_EQUIPPED", "INVSLOT_LAST_EQUIPPED",
    -- Optional dependency
    "Auctionator",
}

files["spec/**/*.lua"] = {
    std = "+busted",
    globals = { "_G" },
    -- The mock defines WoW globals on purpose.
    allow_defined_top = true,
    ignore = { "111", "112", "113", "121", "122" },
}

-- Oversettelser har lange linjer med vilje.
files["GoldFarmTracker/Locales/*.lua"] = { max_line_length = false }
