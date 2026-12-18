# CLAUDE.md – prosjektregler for GoldFarmTracker

WoW-addon som tracker gold farming i dungeons på **World of Warcraft: Forever**.
Design, datamodell og beslutninger står i [DESIGN.md](DESIGN.md) – les den før du endrer oppførsel,
og oppdater den når en beslutning tas.

## Målversjon
- **WoW: Forever** (Classic+, maks level 60, patch 1.60.x), `## Interface: 16001`.
- Klienten bruker samme UI-arkitektur og addon-API som Mainline 12.x, inkludert Midnight-restriksjonene
  ("secret values"). Spilltypen er `camelot`, men `[AllowLoadGameType mainline]` laster også.
- Lua 5.1 (ingen `require`, `dofile`, `goto`, heltallsdivisjon `//` eller bitoperatorer).
- `.toc`-filen er modul-lasteren: filer lastes i den rekkefølgen de står der.

## API-regler
- Bruk moderne, namespacede API-er: `C_Container`, `C_Item`, `C_Timer`, `C_AddOns` osv.
  Den globale `GetItemInfo` finnes ikke på Forever – bruk `C_Item.GetItemInfo`.
- Ikke bruk gamle Classic-API-er (`GetContainerItemInfo`, `GetContainerNumSlots` osv.).
- Ikke bruk `COMBAT_LOG_EVENT_UNFILTERED` (fyrer ikke for addons på Forever).
- Verdier som kan være secret (unit-helse, auras i kamp, noen unit-navn) må sjekkes med
  `issecretvalue` før de sammenlignes, regnes med eller skrives ut.
- Auctionator brukes **kun** via det offentlige API-et `Auctionator.API.v1.*`, alltid med `pcall`
  og med sjekk for at funksjonen finnes. Ikke kopier kode fra Auctionator.
  Funksjoner vi bruker: `GetAuctionPriceByItemLink(callerID, link)`,
  `GetAuctionPriceByItemID(callerID, itemID)`, `RegisterForDBUpdate(callerID, callback)`.
- `UnitLevel`, `GetMoney`, `IsInInstance`, `GetInstanceInfo` og `C_Container.GetContainerItemInfo`
  regnes som ikke-secret (ikke bekreftet i spillet ennå, se DESIGN.md).

## Kodestil
- Alt er `local`. Data og funksjoner deles mellom filer via addon-namespace:
  `local ADDON, ns = ...`.
- Eneste tillatte globaler: `GoldFarmTrackerDB` (SavedVariables), `SLASH_GOLDFARMTRACKER1`,
  `SlashCmdList.GOLDFARMTRACKER` og frame-navn (`GoldFarmTrackerFrame`, `GoldFarmTrackerHistory`).
  Nye globaler må legges inn i `.luacheckrc` med begrunnelse.
- 4 mellomrom innrykk, maks 140 tegn per linje.
- Kommentarer skrives på norsk eller engelsk. **Brukervendt tekst (chat, UI) er engelsk i kjernen** og går
  gjennom en lokaliseringstabell (`L["..."]`) med oversettelser for de store WoW-språkene (se DESIGN.md).
  Ny tekst legges alltid inn på engelsk først.
- Logikk (tracking, prising, bag-telling) skal ikke kalle UI direkte, så den kan testes uten spillet.
- Filoversikt og hvilken fil som eier hva står i DESIGN.md. Nye filer må inn i `.toc` i riktig rekkefølge
  (Locales → Util → Pricing → Bags → Tracking → UI → Commands → Core); mocken laster filene fra `.toc`.
- Nye UI-strenger: legg dem inn på engelsk, og legg til oversettelse i alle filer i `Locales/`
  (samme `%s`/`%d`-rekkefølge og fargekoder som den engelske nøkkelen).
- Ikke endre formatet på `GoldFarmTrackerDB` uten migrering – brukerens historikk må overleve.

## Testing
- `luacheck .` – må være 0 warnings.
- `busted` – tester i `spec/` med en mock av WoW-API-et (`spec/mock/wow.lua`).
- Kjør begge før hver commit. CI (`.github/workflows/ci.yml`) kjører det samme.
- Lokalt oppsett: `luarocks --lua-version=5.1 install luacheck` og `... install busted`.
- Det som bare kan verifiseres i spillet: skriv nøyaktig hva som skal testes
  (`/dump`-kommandoer, hvilken dungeon, forventet resultat).

## Installasjon og release
- Utvikling på Windows: `powershell -ExecutionPolicy Bypass -File scripts\install.ps1`
  lager en junction fra repoet til `_forever_\Interface\AddOns\GoldFarmTracker`. Endringer krever bare `/reload`.
- Release: øk `## Version:` i `.toc`, commit, og push en tag `vX.Y` med samme versjon.
  `.github/workflows/release.yml` lager `GoldFarmTracker-vX.Y.zip` med mappa `GoldFarmTracker/` i roten.

## Arbeidsform
- Små, tydelige commits. Vis plan før større refaktoreringer.
- Nye features fra "Mulige neste features" i DESIGN.md bygges bare etter ja fra Øystein.
