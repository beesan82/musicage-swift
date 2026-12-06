"""BRIEF10: checks that project.yml / codemagic.yaml parse, and that each
entitlements file holds exactly what project.yml's `properties` say.
Run: python3 .work-notes/stages10/check_config.py  (from the repo root)
"""
import pathlib
import plistlib
import sys

import yaml

ROOT = pathlib.Path(__file__).resolve().parents[2]
GROUP = "group.com.musicage.app.swift"

spec = yaml.safe_load((ROOT / "project.yml").read_text())
yaml.safe_load((ROOT / "codemagic.yaml").read_text())
targets = spec["targets"]
ok = True


def check(label, condition):
    global ok
    print(("ok   " if condition else "FAIL ") + label)
    ok = ok and condition


for name in ("MusicageWatch", "MusicageWatchComplication"):
    ent = targets[name]["entitlements"]
    on_disk = plistlib.loads((ROOT / ent["path"]).read_bytes())
    check(f"{name}: file equals project.yml properties", on_disk == ent["properties"])
    check(
        f"{name}: declares the App Group",
        on_disk.get("com.apple.security.application-groups") == [GROUP],
    )

check(
    "MusicageWatch: keeps the ShazamKit entitlement",
    targets["MusicageWatch"]["entitlements"]["properties"].get("com.apple.developer.shazamkit") is True,
)

phone = targets["MusicageSpike"]["entitlements"]
phone_disk = plistlib.loads((ROOT / phone["path"]).read_bytes())
check("MusicageSpike: entitlements entry untouched (path only)", list(phone) == ["path"])
check("MusicageSpike: no App Group", "com.apple.security.application-groups" not in phone_disk)

check(
    "MusicageWatchComplication: links MusicageCore",
    {"package": "MusicageCore"} in targets["MusicageWatchComplication"].get("dependencies", []),
)
check(
    "MusicageWatch: still embeds the complication",
    {"target": "MusicageWatchComplication"} in targets["MusicageWatch"]["dependencies"],
)

core = (ROOT / "Packages/MusicageCore/Sources/MusicageCore/Sync/ComplicationSnapshot.swift").read_text()
check("MusicageCore: same App Group ID in code", f'"{GROUP}"' in core)

sys.exit(0 if ok else 1)
