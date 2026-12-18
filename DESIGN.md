# DESIGN.md – GoldFarmTracker

Living document. Updated whenever a decision is made. The newest decisions are at the bottom of the log.

## Goal
Show how much gold (including loot value) you earn per run and per farm session, split per dungeon,
so you can compare dungeons and runs on WoW: Forever and see which runs paid off most.

## Files (load order from the .toc)
| File | Contents |
|---|---|
| `Locales/enUS.lua` | `ns.L`: keys are the English strings; missing keys fall back to English |
| `Locales/<locale>.lua` | Overrides when `GetLocale()` matches (deDE, frFR, esES+esMX, ruRU, ptBR, zhCN) |
| `Util.lua` | `ns.DEFAULTS`, `ns.state`, formatting, `ns.getMoney` (secret-value guard), `ns.lower` |
| `Pricing.lua` | `ns.Pricing`: Auctionator/vendor price, cache, AH-scan callback |
| `Bags.lua` | `ns.Bags`: item keys, counting bags + equipment, value delta, loot list, v2 base migration |
| `Tracking.lua` | `ns.Tracking`: runs, farm sessions, segments, stats, zone logic, SavedVariables migration |
| `UI.lua` | `ns.UI`: live window and history window |
| `Commands.lua` | `/gft` |
| `Core.lua` | Event frame, `ADDON_LOADED` init, 1 s ticker |

Logic files (Pricing, Bags, Tracking) never call UI. Core calls `UI.update()` after events and ticks.

## Features (v3.0)
- **Key:** each dungeon + difficulty is tracked separately, `key = "<instanceID>:<difficultyID>"`
  (from `GetInstanceInfo()` returns 8 and 3).
- **Run:** starts when you enter a `party`/`raid`/`scenario` instance at level ≥ `minLevel` (60),
  ends when you leave alive.
  - Dying and ghost-running out and back in continues the same run.
  - Resurrecting outside (spirit healer, `PLAYER_UNGHOST` outside an instance) ends the run.
  - `/reload` and relog within `resumeWindow` (10 min) continue the same run; the time away is subtracted.
    Decided by the `PLAYER_ENTERING_WORLD` args `isInitialLogin`/`isReloadingUi`.
  - Ordinary loading screens (in/out of an instance, ghost run) count as play time, however long they are.
  - Older than `resumeWindow` → the run ends at `lastSeen` (stale).
  - Runs shorter than `minDuration` (30 s) are not saved.
  - Each run saves a **loot list**: items whose count went above the start count, using the highest count reached
    during the run (so items sold mid-run still show), valued at the current price, most valuable first,
    at most `lootPerRun` (25) entries.
- **Farm session:** everything from the first run until you have been outside all dungeons for `sessionTimeout`
  (20 min), across dungeons. It counts as finished at the time you **last left a dungeon** (snapshot of time,
  gold and loot), so the wait before the timeout does not count. `/gft end` ends it now.
  - **Segments:** a continuous stretch in one dungeon, from the first run's start to the last run's end,
    including resets and running in/out. Starting a run in another dungeon closes the segment and adds it to
    `session.dungeons[key]`. Travel between dungeons only counts in the session total.
    A → B → A adds both A segments to the same dungeon entry.
  - Sessions with no finished runs or shorter than `minDuration` are not saved.
- **Value** = Δgold (`GetMoney`) + Δloot value in bags and equipment.
  - Counted: everything in bags 0–`NUM_TOTAL_EQUIPPED_BAG_SLOTS`, the bags themselves, and equipped slots 1–19.
    Value is Σ (count now − count at start) × price.
  - Item key = the item string from the link with **linkLevel (field 9) and specializationID (field 10) cleared**,
    so spec changes and level do not change the key. Enchant, suffix and uniqueID are kept.
  - Selling to a vendor/AH inside the instance nets ~0 (item down, gold up).
  - Equipping a looted BoE, or swapping gear, nets 0 (the item just moves between bag and equipment).
  - Bound/unbound is remembered from the **first time** the key was seen in the run/session (`bound[key]`).
    A looted BoE you equip keeps its AH price. Equipped items count as bound.
- **Price per item:**
  - Soulbound: vendor price.
  - Otherwise, if Auctionator is loaded and `useAH`: `max(vendor, floor(AH × ahCut))`, `ahCut = 0.95`.
  - Without Auctionator: vendor price.
  - Cached per key + bound flag; cleared at the start of each run, on `/gft ah`, and when Auctionator reports
    a new scan (`RegisterForDBUpdate`, if it exists).
- **Secret values:** if `GetMoney()` is a secret value, one warning is printed and gold stops updating (no crash).
- **UI:** live window (draggable, position saved, right-click opens history). History window with tabs
  Dungeon / All dungeons / Sessions / Top 3, plus a session detail view (click a session) listing each dungeon
  with its runs. ESC closes it. Rows in All dungeons and Sessions are clickable; items show tooltips.
- **Language:** English core via `L["..."]`, translations in `Locales/`.

## Data model (`GoldFarmTrackerDB`, version 3)
```lua
GoldFarmTrackerDB = {
  version  = 3,
  nextId   = <number>,                    -- last used session id
  runs     = { { key, name, diff, date, dur, gold, items,
                 session = <id>|nil,      -- nil for runs from v2
                 loot = { { link, n, value }, ... } | nil }, ... },
  sessions = { { id, date, dur, gold, items, runs,
                 dungeons = { [key] = { name, diff, dur, gold, items, runs } },
                 order = { key, ... } }, ... },   -- dungeons in the order you finished a run there
  current  = nil | { key, name, diff, session, startTime, startMoney, base, bound, peak, gold, items, lastSeen },
  session  = nil | { id, startTime, startMoney, base, bound, gold, items, runs, lastSeen, dungeons, order,
                     exitTime?, exitGold?, exitItems?,
                     seg = nil | { key, name, diff, startTime, gold, items, runs, endTime?, endGold?, endItems? } },
  settings = { minLevel, minDuration, resumeWindow, sessionTimeout, useAH, ahCut, show, onlyInRun, lootPerRun, pos? },
  lastKey  = "<instanceID>:<difficultyID>" | nil,
}
```
- All amounts in copper, all times in seconds (`time()`).
- `base` = counts at start `{ [itemKey] = count }`; `bound` = `{ [itemKey] = true/false }`;
  `peak` = highest count above base during the run.
- `seg.gold`/`seg.items` are the session's running totals when the segment started; `endGold`/`endItems` when
  its last run ended.

### Migration
- **v2 → v3:** each old per-dungeon session becomes a farm session with one dungeon entry and gets an id.
  An active v2 session becomes an active farm session with an open segment. Old runs have no `session` and no
  `loot` (shown as "no item log"). A `sessionTimeout` still at the old default (600) becomes the new default (1200).
- **v2.0 base keys** (full hyperlink + `"#b"`, no equipment) are converted on load, and the gear worn at that
  moment is added to `base` so it does not count as loot.

## Verified API (December 2026)
| API | Status |
|---|---|
| `Auctionator.API.v1.GetAuctionPriceByItemLink(callerID, link)` | In Auctionator v354, returns copper or nil. Reported working on Forever. |
| `Auctionator.API.v1.GetAuctionPriceByItemID(callerID, itemID)` | In v354. `itemID` must be a number. |
| `Auctionator.API.v1.RegisterForDBUpdate(callerID, cb)` | In Auctionator's ModernAH part (loads for `mainline`, which Forever loads). **Confirm in game.** |
| `GetMoney`, `IsInInstance`, `GetInstanceInfo`, `C_Container.GetContainerItemInfo` | No source marks them secret. **Confirm in game.** |
| `ContainerItemInfo.hyperlink`, `.isBound`, `.itemID`, `.hasNoValue` | Documented on warcraft.wiki.gg. |
| Global `GetItemInfo` | Gone on Forever – use `C_Item.GetItemInfo` (sellPrice = return 11). |

## Known weaknesses
- Enchanting gear mid-run changes its key (enchantID). Bound gear still nets 0, since both keys get vendor price.
- A run in progress when you update from v2.0 uses your gear at load time as its base.
- The history window shows at most 20 rows (no scrolling yet).
- Translations are machine-made and need review by native speakers.

## Possible next features (ask Øystein before building)
- Repair costs as a separate number ("net / gross").
- Minimap button or LibDataBroker support.
- Export runs/sessions to CSV (copy window).
- Graph of gold/hour per session in the history window.
- Shared stats with a friend via addon messages.
- Scrolling in the history window.

## Decision log
- **2026-12-18** – Auctionator is used only via `Auctionator.API.v1`, with `pcall` and existence checks.
  We copy no code from Auctionator (its authors ask for that in their AGENTS.md).
- **2026-12-18** – Tooling: luacheck + busted (Lua 5.1), CI on GitHub Actions, release zip on tag `v*`
  (tag must match `## Version:` in the `.toc`).
- **2026-12-18** – Development on Windows via a junction from the repo to the AddOns folder (`scripts/install.ps1`).
- **2026-12-18** – Fixed four v2.0 bugs: normalized item keys (spec change), equipment counted and bound state
  remembered from first sight (equipping a BoE), loading screens not subtracted (only login/reload), `/gft`
  understands uppercase æøå. Added a secret-value guard on `GetMoney`.
- **2026-12-18** – Language: English is the core language, with localization for the major WoW locales.
  Norwegian is not a WoW client language. Replaces the rule about Norwegian UI text.
- **2026-12-18** – Refactored into the files above with a shared `ns`; `GoldFarmTracker_ShowHistory` is gone
  (now `ns.UI.ShowHistory`). Approved by Øystein.
- **2026-12-18** – v3.0 (approved by Øystein): farm sessions span dungeons and are split per dungeon via segments,
  replacing "new dungeon = new session". Default session timeout 20 min. Runs are saved inside their session.
  Each run saves a loot list; the history window gets a Top 3 view with each run's best items.
  Slash commands are English, with the v2 Norwegian commands kept as aliases.
