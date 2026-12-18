# DESIGN.md – GoldFarmTracker

Levende dokument. Oppdateres når en beslutning tas. Siste beslutninger står nederst i loggen.

## Mål
Vise hvor mye gull (inkl. verdi av loot) du tjener per run og per farming-økt i hver dungeon,
slik at du kan sammenligne dungeons og runs på WoW: Forever.

## Features (v2.0)
- **Nøkkel:** hver dungeon + difficulty trackes separat, `key = "<instanceID>:<difficultyID>"`
  (fra `GetInstanceInfo()` retur 8 og 3).
- **Run:** starter når du går inn i en `party`/`raid`/`scenario`-instance på level ≥ `minLevel` (60),
  slutter når du går ut levende.
  - Død og ghost-run ut og inn igjen fortsetter samme run.
  - Gjenopplivet ute (spirit healer, `PLAYER_UNGHOST` utenfor instance) avslutter runen.
  - `/reload` og relog innen `resumeWindow` (10 min) fortsetter samme run; tiden du var borte
    (gap > 15 sek) trekkes fra.
  - Eldre enn `resumeWindow` → runen avsluttes ved `lastSeen` (stale).
  - Runs kortere enn `minDuration` (30 sek) lagres ikke.
- **Økt:** sammenhengende tid i samme dungeon på tvers av runs, inkl. reset og løping inn/ut.
  - Ny dungeon (annen key) avslutter økten og starter en ny.
  - Avsluttes `sessionTimeout` (10 min) etter at du gikk ut uten ny run, og regnes som ferdig
    fra **tidspunktet du gikk ut** (snapshot av tid, gull og loot), så ventetiden ikke teller.
  - Økter uten fullførte runs eller kortere enn `minDuration` lagres ikke.
- **Verdi** = Δgull (`GetMoney`) + Δloot-verdi i bagene.
  - Bagene telles per `hyperlink` (+ `#b` hvis `isBound`), og verdien er Σ (antall nå − antall ved start) × pris.
  - Salg til vendor/AH inne i instancen gir derfor ~0 netto (item ned, gull opp).
- **Pris per item:**
  - Soulbound: vendorpris.
  - Ellers, hvis Auctionator er lastet og `useAH`: `max(vendor, floor(AH × ahCut))`, `ahCut = 0.95`.
  - Uten Auctionator: vendorpris.
  - Prisene caches per nøkkel og tømmes ved start av hver run (og ved `/gft ah`).
- **UI:** live-vindu (drabart, posisjon lagres, høyreklikk åpner historikk) og historikkvindu med
  modusene dungeon / alle / økter. ESC lukker historikk.
- **Kommandoer:** `/gft` (se README).

## Datamodell (`GoldFarmTrackerDB`)
```lua
GoldFarmTrackerDB = {
  runs     = { { key, name, diff, date, dur, gold, items }, ... },        -- ferdige runs
  sessions = { { key, name, diff, date, dur, gold, items, runs }, ... },  -- ferdige økter
  current  = nil | { key, name, diff, startTime, startMoney, base, gold, items, lastSeen },
  session  = nil | { key, name, diff, startTime, startMoney, base, gold, items, runs, lastSeen,
                     exitTime?, exitGold?, exitItems? },
  settings = { minLevel, minDuration, resumeWindow, sessionTimeout, useAH, ahCut, show, onlyInRun, pos? },
  lastKey  = "<instanceID>:<difficultyID>" | nil,
}
```
- Alle beløp i kobber, alle tider i sekunder (`time()`).
- `base` = bag-telling ved start: `{ [hyperlink .. ("#b" | "")] = antall }`.
- `gold`/`items` på `current`/`session` er løpende verdier, oppdateres av ticker (1 sek).

## Verifisert API (desember 2026)
| API | Status |
|---|---|
| `Auctionator.API.v1.GetAuctionPriceByItemLink(callerID, link)` | Finnes i Auctionator v354, gir kobber eller nil. Rapportert å virke på Forever. |
| `Auctionator.API.v1.GetAuctionPriceByItemID(callerID, itemID)` | Finnes i v354. `itemID` må være number. |
| `Auctionator.API.v1.RegisterForDBUpdate(callerID, cb)` | Finnes i Auctionators ModernAH-del (lastes for `mainline`, som Forever laster). **Må bekreftes i spillet.** |
| `GetMoney`, `IsInInstance`, `GetInstanceInfo`, `C_Container.GetContainerItemInfo` | Ingen kilde markerer dem som secret. **Må bekreftes i spillet.** |
| `ContainerItemInfo.hyperlink`, `.isBound`, `.itemID`, `.hasNoValue` | Dokumentert på warcraft.wiki.gg. |
| Global `GetItemInfo` | Finnes ikke på Forever – bruk `C_Item.GetItemInfo` (sellPrice = retur 11). |

## Kjente svakheter (ikke fikset ennå)
- Bytter du spec midt i en run, endres item-linkene; nettoen blir ~0 bare hvis item-info er lastet for begge.
- Utstyrer du et BoE-item du lootet, telles det som tap til AH-pris.
- Lasteskjermer over 15 sek trekkes fra tiden som om du var logget ut.
- `/gft Økt` med stor Ø gjenkjennes ikke (`string.lower` håndterer ikke æøå).

## Mulige neste features (spør Øystein før de bygges)
- Loot-logg per run: topp 5 mest verdifulle items.
- Repair-kostnader som eget tall ("netto / brutto").
- Minimap-knapp eller LibDataBroker-støtte.
- Eksport av runs/økter til CSV (kopier-vindu).
- Graf over g/time per økt i historikkvinduet.
- Delte stats med en venn via addon-meldinger.

## Beslutningslogg
- **2026-12-18** – Auctionator brukes bare via `Auctionator.API.v1`, med `pcall` og eksistenssjekk.
  Vi kopierer ingen kode fra Auctionator (forfatterne ber om det i sin AGENTS.md).
- **2026-12-18** – Verktøy: luacheck + busted (Lua 5.1), CI på GitHub Actions, release-zip ved tag `v*`
  (tag må matche `## Version:` i `.toc`).
- **2026-12-18** – Utvikling på Windows via junction fra repoet til AddOns-mappa (`scripts/install.ps1`).
- **Foreslått, venter på ja:** refaktorering til `Util`, `Pricing`, `Bags`, `Tracking`, `UI`, `Commands`, `Core`
  med delt `ns`; `GoldFarmTracker_ShowHistory` → `ns.ShowHistory`. SavedVariables-formatet beholdes.
