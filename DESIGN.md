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
  - `/reload` og relog innen `resumeWindow` (10 min) fortsetter samme run; tiden du var borte trekkes fra.
    Det avgjøres av `PLAYER_ENTERING_WORLD`-argumentene `isInitialLogin`/`isReloadingUi`.
  - Vanlige lasteskjermer (inn/ut av instance, ghost-run) teller som spilletid, uansett hvor lange de er.
  - Eldre enn `resumeWindow` → runen avsluttes ved `lastSeen` (stale).
  - Runs kortere enn `minDuration` (30 sek) lagres ikke.
- **Økt:** sammenhengende tid i samme dungeon på tvers av runs, inkl. reset og løping inn/ut.
  - Ny dungeon (annen key) avslutter økten og starter en ny.
  - Avsluttes `sessionTimeout` (10 min) etter at du gikk ut uten ny run, og regnes som ferdig
    fra **tidspunktet du gikk ut** (snapshot av tid, gull og loot), så ventetiden ikke teller.
  - Økter uten fullførte runs eller kortere enn `minDuration` lagres ikke.
- **Verdi** = Δgull (`GetMoney`) + Δloot-verdi i bagene og utstyret.
  - Telles: alt i bag 0–`NUM_TOTAL_EQUIPPED_BAG_SLOTS`, selve bagene, og utstyrte slots 1–19.
    Verdien er Σ (antall nå − antall ved start) × pris.
  - Nøkkel = item-strengen fra linken med **linkLevel (felt 9) og specializationID (felt 10) tømt**,
    så spec-bytte og level ikke endrer nøkkelen. Enchant, suffix og uniqueID beholdes.
  - Salg til vendor/AH inne i instancen gir ~0 netto (item ned, gull opp).
  - Å ta på seg en lootet BoE, eller bytte gear, gir 0 (itemet flytter bare mellom bag og utstyr).
  - Bundet/ubundet huskes fra **første gang** nøkkelen ble sett i runen/økten (`bound[key]`).
    En BoE du lootet og tar på deg beholder dermed AH-prisen. Utstyrte items regnes som bundet.
- **Secret values:** er `GetMoney()` en secret value, skrives én advarsel og gull slutter å oppdateres
  (ingen krasj).
- **Pris per item:**
  - Soulbound: vendorpris.
  - Ellers, hvis Auctionator er lastet og `useAH`: `max(vendor, floor(AH × ahCut))`, `ahCut = 0.95`.
  - Uten Auctionator: vendorpris.
  - Prisene caches per nøkkel + bundet-flagg og tømmes ved start av hver run (og ved `/gft ah`).
  - Hyperlink til Auctionator: siste link vi så for nøkkelen, ellers `C_Item.GetItemInfo(itemString)`.
- **UI:** live-vindu (drabart, posisjon lagres, høyreklikk åpner historikk) og historikkvindu med
  modusene dungeon / alle / økter. ESC lukker historikk.
- **Kommandoer:** `/gft` (se README).

## Datamodell (`GoldFarmTrackerDB`)
```lua
GoldFarmTrackerDB = {
  runs     = { { key, name, diff, date, dur, gold, items }, ... },        -- ferdige runs
  sessions = { { key, name, diff, date, dur, gold, items, runs }, ... },  -- ferdige økter
  current  = nil | { key, name, diff, startTime, startMoney, base, bound, gold, items, lastSeen },
  session  = nil | { key, name, diff, startTime, startMoney, base, bound, gold, items, runs, lastSeen,
                     exitTime?, exitGold?, exitItems? },
  settings = { minLevel, minDuration, resumeWindow, sessionTimeout, useAH, ahCut, show, onlyInRun, pos? },
  lastKey  = "<instanceID>:<difficultyID>" | nil,
}
```
- Alle beløp i kobber, alle tider i sekunder (`time()`).
- `base` = telling ved start: `{ [itemKey] = antall }`, der itemKey er normalisert item-streng (se over).
- `bound` = `{ [itemKey] = true/false }`, bundet-tilstand første gang nøkkelen ble sett.
- **Migrering:** v2.0 lagret `base` med full hyperlink + `"#b"` og uten utstyr. Mangler `bound` ved
  innlasting, gjøres nøklene om, og utstyret du har på deg da legges i `base` så det ikke telles som loot.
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

## Kjente svakheter
- Enchanter du gear midt i en run, endres nøkkelen (enchantID). Bundet gear gir likevel 0 netto, fordi begge
  nøklene får vendorpris.
- En run som pågikk da du oppdaterte fra v2.0, får utstyret slik det var ved innlasting som base.

## Mulige neste features (spør Øystein før de bygges)
- Loot-logg per run: topp 5 mest verdifulle items.
- Repair-kostnader som eget tall ("netto / brutto").
- Minimap-knapp eller LibDataBroker-støtte.
- Eksport av runs/økter til CSV (kopier-vindu).
- Graf over g/time per økt i historikkvinduet.
- Delte stats med en venn via addon-meldinger.

## Beslutningslogg
- **2026-12-18** – Språk: engelsk er kjernespråket i addonen, med lokalisering for de største WoW-språkene
  (`GetLocale()`: deDE, frFR, esES/esMX, ruRU, ptBR, zhCN, zhTW, koKR, itIT). Norsk finnes ikke som WoW-klientspråk.
  Gjøres sammen med refaktoreringen (egen `Locales/`-mappe). Erstatter regelen om norsk UI-tekst.
- **2026-12-18** – Auctionator brukes bare via `Auctionator.API.v1`, med `pcall` og eksistenssjekk.
  Vi kopierer ingen kode fra Auctionator (forfatterne ber om det i sin AGENTS.md).
- **2026-12-18** – Verktøy: luacheck + busted (Lua 5.1), CI på GitHub Actions, release-zip ved tag `v*`
  (tag må matche `## Version:` i `.toc`).
- **2026-12-18** – Utvikling på Windows via junction fra repoet til AddOns-mappa (`scripts/install.ps1`).
- **2026-12-18** – Fikset fire feil fra v2.0 (etter ønske fra Øystein): normaliserte item-nøkler (spec-bytte),
  utstyr telles og bundet-tilstand huskes fra første gang (BoE som tas på), lasteskjermer trekkes ikke fra
  (bare login/reload), `/gft` forstår store æøå. Lagt til secret value-vakt på `GetMoney`.
- **Foreslått, venter på ja:** refaktorering til `Util`, `Pricing`, `Bags`, `Tracking`, `UI`, `Commands`, `Core`
  med delt `ns`; `GoldFarmTracker_ShowHistory` → `ns.ShowHistory`. SavedVariables-formatet beholdes.
