# Farm My Gold Bro

A WoW: Forever addon (Interface 16001) that tracks gold farming in dungeons.

## What it does
- **Every run:** time, gold, value of the loot, gold per minute, compared with your average and record in that dungeon.
  Each run also saves its loot list (most valuable items first).
- **Farm sessions:** everything from your first run until you stop farming, across dungeons, including resets
  and travel. The session is split per dungeon, so you can see how each dungeon did inside the same evening.
  A session ends after 20 minutes outside any dungeon (`/gft timeout N`), counted from when you last left a dungeon.
- **Top 3:** the three most valuable runs (all dungeons or just this one), each with its best items.
- **Each dungeon ID + difficulty is tracked separately.**
- **Auctionator:** if installed, loot is valued at the AH price minus 5 % (never below vendor price), and prices refresh
  after each AH scan. Soulbound items use vendor price. Without Auctionator, vendor price is used.
- Selling loot to a vendor inside the dungeon does not count twice, and equipping a BoE you looted keeps its value.
- **Languages:** English, with German, French, Spanish, Russian, Portuguese and Simplified Chinese translations
  (machine-made for now, corrections welcome).

## Install
**Normal:** download `GoldFarmTracker-vX.Y.zip` from [Releases](../../releases) and unzip it into
`World of Warcraft\_forever_\Interface\AddOns\`.

**For development (Windows):** run from the repo
```powershell
powershell -ExecutionPolicy Bypass -File scripts\install.ps1
```
This creates a link (junction) from the AddOns folder to `GoldFarmTracker/` in the repo, so changes only need `/reload`.
Use `-WowPath "D:\..."` if WoW is somewhere else, and `-Uninstall` to remove the link.

## Commands
| Command | |
|---|---|
| `/gft` | show/hide the window |
| `/gft history` | runs in this/last dungeon |
| `/gft all` | all dungeons ranked by gold per hour |
| `/gft sessions` | past farm sessions (click one to see its runs) |
| `/gft session N` | runs in session N, split per dungeon (1 = latest; no number = current) |
| `/gft top` / `/gft top here` | top 3 runs with their items (all dungeons / this dungeon) |
| `/gft new` / `/gft stop` | new run / end run |
| `/gft end` | end the farm session now |
| `/gft ah` | Auctionator prices on/off |
| `/gft timeout N` | minutes outside before the session ends (default 20) |
| `/gft minlevel N` | lowest level that is tracked (default 60) |
| `/gft auto` | always show the window, or only during runs/sessions |
| `/gft reset confirm` | delete all history |

The Norwegian commands from v2 (`hist`, `alle`, `økt`, `ny`, `stopp`, `slett ja`) still work.
Right-click the window for history, drag to move. Hover an item in the Top 3 view to see its tooltip.

## Development
- `luacheck .` and `busted` must pass before every commit (CI runs the same).
- Code rules are in [CLAUDE.md](CLAUDE.md), design and decisions in [DESIGN.md](DESIGN.md).
- Release: bump `## Version:` in the `.toc`, push a tag `vX.Y` with the same version, and GitHub Actions builds the zip.
