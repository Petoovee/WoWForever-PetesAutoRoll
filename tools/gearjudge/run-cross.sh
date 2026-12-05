#!/bin/bash
# Pete's AutoRoll Connector: Gear Judge's simulation against Sharpie's Gear Judge itself: every class at
# levels 15, 30, 45, 55 and 60 is scored by Gear Judge as the logged-in character (MODE=real) and
# simulated as a party member of a logged-in ME (MODE=sim), on the same gear and items.
# Every line should say "same". Usage: tools/gearjudge/run-cross.sh [ME, default MAGE]
cd "$(dirname "$0")"
SGJ="${SGJ:-/games/battlenet/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/SharpiesGearJudge}"
C="$(cd ../../PetesAutoRoll_GearJudge && pwd)"
ME="${1:-MAGE}"
T=$(mktemp -d)
for cl in WARRIOR PALADIN HUNTER ROGUE PRIEST SHAMAN MAGE WARLOCK DRUID; do for lv in 15 30 45 55 60; do
	MODE=real CLASS=$cl LEVEL=$lv SGJ_CLASS=$cl SGJ_LEVEL=$lv lua5.1 cross.lua "$SGJ" "$C" 2>&1 | grep -v "^LOAD ERROR\|^loaded\|Loaded" > "$T/real.txt"
	MODE=sim CLASS=$cl LEVEL=$lv SGJ_CLASS=$ME SGJ_LEVEL=40 lua5.1 cross.lua "$SGJ" "$C" 2>&1 | grep -v "^LOAD ERROR\|^loaded\|Loaded" > "$T/sim.txt"
	if cmp -s "$T/real.txt" "$T/sim.txt"; then echo "same  $cl $lv"; else echo "DIFF  $cl $lv"; paste "$T/real.txt" "$T/sim.txt" | awk -F'\t' '$1 != $2'; fi
done; done
rm -rf "$T"
