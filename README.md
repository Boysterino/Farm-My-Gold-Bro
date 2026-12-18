# Farm My Gold Bro

WoW: Forever-addon (Interface 16001) som tracker gold farming i dungeons.

## Hva den gjør
- **Hver dungeon ID + difficulty trackes separat.**
- **Hver run:** tid, gull, verdi av loot, gull/min. Sammenlignes med snittet og rekorden i samme dungeon.
- **Økter:** sammenhengende tid fra første run til du slutter, inkludert reset og løping mellom runs. Bytter du dungeon, starter en ny økt. Økten avsluttes etter 10 min ute (`/gft timeout N`).
- **Auctionator:** er Auctionator installert, verdsettes loot til AH-pris minus 5 % (minst vendorpris). Soulbound items får vendorpris. Uten Auctionator brukes vendorpris.

## Installering
Kopier mappen `GoldFarmTracker` til `World of Warcraft\_forever_\Interface\AddOns\`.

## Kommandoer
| Kommando | |
|---|---|
| `/gft` | vis/skjul vindu |
| `/gft hist` | runs i denne/siste dungeon |
| `/gft alle` | alle dungeons rangert etter gull per time |
| `/gft økt` | tidligere økter |
| `/gft ny` / `/gft stopp` | ny run / avslutt run |
| `/gft økt stopp` | avslutt økten nå |
| `/gft ah` | Auctionator-priser av/på |
| `/gft timeout N` | minutter ute før økten avsluttes |
| `/gft minlevel N` | laveste level som trackes (standard 60) |
| `/gft slett ja` | slett all historikk |

Høyreklikk vinduet for historikk, dra for å flytte.
