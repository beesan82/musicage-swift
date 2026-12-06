"""BRIEF11: checks that no entitlements file or project.yml `properties`
declares com.apple.developer.shazamkit, that each file with `properties`
holds exactly what project.yml says, and that the App Groups are unchanged.
Run: python3 .work-notes/stages11/check_config.py  (from anywhere)
"""
import pathlib
import plistlib
import sys

import yaml

ROOT = pathlib.Path(__file__).resolve().parents[2]
GROUP = "group.com.musicage.app.swift"
SHAZAM = "com.apple.developer.shazamkit"

spec = yaml.safe_load((ROOT / "project.yml").read_text())
targets = spec["targets"]
ok = True


def check(label, condition):
    global ok
    print(("ok   " if condition else "FAIL ") + label)
    ok = ok and condition


for name, target in targets.items():
    ent = target.get("entitlements")
    if not ent:
        continue
    on_disk = plistlib.loads((ROOT / ent["path"]).read_bytes())
    check(f"{name}: file has no {SHAZAM}", SHAZAM not in on_disk)
    if "properties" in ent:
        check(f"{name}: properties have no {SHAZAM}", SHAZAM not in ent["properties"])
        check(f"{name}: file equals project.yml properties", on_disk == ent["properties"])

phone = targets["MusicageSpike"]["entitlements"]
phone_disk = plistlib.loads((ROOT / phone["path"]).read_bytes())
check("MusicageSpike: entitlements entry is path only", list(phone) == ["path"])
check("MusicageSpike: file is an empty dict", phone_disk == {})

for name in ("MusicageWatch", "MusicageWatchComplication"):
    disk = plistlib.loads((ROOT / targets[name]["entitlements"]["path"]).read_bytes())
    check(f"{name}: App Group only", disk == {"com.apple.security.application-groups": [GROUP]})

leftover = [
    str(p.relative_to(ROOT))
    for p in ROOT.rglob("*.entitlements")
    if SHAZAM in p.read_text()
]
check(f"no *.entitlements file mentions {SHAZAM} ({leftover})", not leftover)

sys.exit(0 if ok else 1)
