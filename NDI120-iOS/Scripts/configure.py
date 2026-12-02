#!/usr/bin/env python3
"""Configure bundle IDs and team, keeping a timestamped backup."""
import argparse
from datetime import datetime
from pathlib import Path
import re
import shutil

parser = argparse.ArgumentParser()
parser.add_argument("--bundle-id", required=True)
parser.add_argument("--team-id", required=True)
args = parser.parse_args()
if not re.fullmatch(r"[A-Za-z][A-Za-z0-9-]*(?:\.[A-Za-z0-9-]+)+", args.bundle_id):
    parser.error("bundle-id 需为反向域名格式，例如 com.yourcompany.NDI120")
if not re.fullmatch(r"[A-Z0-9]{10}", args.team_id):
    parser.error("team-id 需为 Apple 开发团队的 10 位大写标识")
root = Path(__file__).resolve().parents[1]
file = root / "Config/Local.xcconfig"
if file.exists():
    backup = file.with_name(file.name + "." + datetime.now().strftime("%Y%m%d-%H%M%S-%f") + ".bak")
    shutil.copy2(file, backup)
    print("Backup:", backup)
file.write_text(f"NDI_BUNDLE_BASE = {args.bundle_id}\nNDI_APP_GROUP = group.{args.bundle_id}\nNDI_TEAM_ID = {args.team_id}\n", encoding="utf-8")
print("Configured:", file)
