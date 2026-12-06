# Pete's AutoRoll: maintenance notes

## Layout

One folder per addon, each linked into the game's AddOns folder:

- `PetesAutoRoll/`: the addon. Rolls on recipes and enchanting materials itself; gear goes by the
  rules of one connector, which it loads on demand.
- `PetesAutoRoll_Pawn/`: Pete's AutoRoll Connector: Pawn.
- `PetesAutoRoll_GearJudge/`: Pete's AutoRoll Connector: Gear Judge (Sharpie's Gear Judge).
- `tools/`: offline checks, not part of any addon.

## Connectors

A connector's TOC has `## LoadOnDemand: 1`, `## Group: PetesAutoRoll`, its dependencies, and
`## X-PetesAutoRoll-Connector: <label>`, which is how Pete's AutoRoll finds it. Pete's AutoRoll
loads one when its saved data arrives (its ADDON_LOADED, before PLAYER_LOGIN): the one ticked on
its settings page (`PetesAutoRollDB.connector`), else the first by label the game can load. A
connector registers its rules through the global `PetesAutoRoll` API (top of
`PetesAutoRoll/PetesAutoRoll.lua`).

## The roll log

Every roll Pete's AutoRoll makes goes into `PetesAutoRollDB.log` (the last 50: time, item, roll,
reason, and the lines a gear rule added with `PetesAutoRoll.RollNote`). `/par log [number]`
prints them. It is kept in memory during play and reaches the saved file at logout or reload, so
after a run, log out or `/reload` before reading the file.

## Checks

```sh
lua5.1 tools/test-connectors.lua PetesAutoRoll                 # picking and loading a connector, the settings page
cd tools/gearjudge && lua5.1 test-flow.lua ../../PetesAutoRoll_GearJudge/GearJudge.lua   # the gear rule and the report
tools/gearjudge/run-cross.sh                                   # the simulation against Gear Judge itself (below)
cd tools/gearjudge && lua5.1 roles.lua "$SGJ" ../../PetesAutoRoll_GearJudge   # group role -> Gear Judge profile ($SGJ: its folder)
```

## Judging party members without Gear Judge

`PetesAutoRoll_GearJudge/Simulate.lua` runs Gear Judge's own parts for a party member from an
inspect (its header says how and what it can't know). Gear Judge reads the logged-in character
everywhere, so this leans on its internals, not on its public API, and a Gear Judge update can
break it or make it drift.

`tools/gearjudge/run-cross.sh [CLASS]` loads the installed Gear Judge's real files into a stand-in
game and, for every class at levels 15, 30, 45, 55 and 60, compares Gear Judge's own judgement of
the logged-in character with the simulation of the same character as a party member of a CLASS
(default Mage). Every line should say `same` (it did for all 45, from a Mage, Hunter, Warrior,
Priest, Druid and Warlock, against Gear Judge 3.10.0). It also checks that a simulation leaves the
logged-in character's own scores, Gear Judge's fields and its functions' environments as they were.
The stand-in gear has no talents, buffs or gem sockets.

In the game, `/par gjcheck` judges you the simulated way for the gear in your bags, beside Gear
Judge's own numbers (on the profile Gear Judge judges you by, whatever your group role).

### Roles

You roll for the role you play. With a group role set, everyone (you too, for Need as well) is
judged on that role's Gear Judge leveling profile: the dungeon row inside a dungeon
(Leveling_TankDungeon, Leveling_HealerDungeon), the solo row outside (Leveling_Tank,
Leveling_Healer). A damage role, no role, or level 60 leaves it to Gear Judge's own pick from
talents. With no role set, your own Need goes by Gear Judge's real number on the profile you
have in Gear Judge. Members running Gear Judge answer on whatever they picked there.

### After a Gear Judge update

1. Run `tools/gearjudge/run-cross.sh` (and with one or two other classes). A `DIFF` line shows
   which items moved; a stand-in load error shows a part the stand-in game needs.
2. If a function `Simulate.lua` swaps or calls was renamed or moved, the simulation reports
   "Gear Judge error" in the party report (once to the error handler). The ones it depends on:
   `GetTotalCharacterScore`, `GetComparisonSlot`, `ApplyWeightPipeline`, `GetLevelingRow`,
   `ForeverHitCapCorrection`, `ForeverExpertiseCorrection`, `GetRawItemStats`, `StatCache`,
   `PendingModules` (read before Gear Judge drops it at login), `TalentSpellIDs`, and the fields
   `As` in `Simulate.lua` sets.
3. `GearPower` and the gear tables in `Simulate.lua` copy Gear Judge's `GetGearPower` (Helpers.lua),
   which reads the logged-in character's gear through a file-local function. Compare them with
   Gear Judge's after an update.
4. Gear Judge files that copy `UnitLevel`, `UnitClass` or `GetInventoryItemLink` into file locals
   can't be pointed at a party member. A function that moves into such a file, or starts reading
   "player" there, shows up as a `DIFF`.
