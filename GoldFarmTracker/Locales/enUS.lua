-- English is the core language. Keys are the English strings themselves, so a
-- missing translation falls back to English. Other locale files override
-- entries when GetLocale() matches.
local _, ns = ...

ns.L = setmetatable({}, {
    __index = function(_, key) return key end,
})
