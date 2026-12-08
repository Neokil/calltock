#!/usr/bin/env python3
"""Copy named XCTest screenshot attachments into the README asset directory."""

import json
import shutil
import sys
from pathlib import Path


if len(sys.argv) != 2:
    raise SystemExit("Usage: export-ui-screenshots.py <xcresult-attachments-directory>")

attachments_dir = Path(sys.argv[1])
manifest_path = attachments_dir / "manifest.json"
manifest = json.loads(manifest_path.read_text())
assets_dir = Path("Assets/Screenshots")
assets_dir.mkdir(parents=True, exist_ok=True)

expected = {
    "popover.png": "popover.png",
    "fullscreen-notification.png": "fullscreen-notification.png",
}

for output_name, attachment_name in expected.items():
    matches = []
    expected_stem = Path(attachment_name).stem.lower()
    for test in manifest:
        for attachment in test.get("attachments", []):
            suggested_stem = Path(attachment.get("suggestedHumanReadableName", "")).stem.lower()
            if suggested_stem.startswith(expected_stem):
                matches.append(attachments_dir / attachment["exportedFileName"])

    if len(matches) != 1:
        raise SystemExit(f"Expected one XCTest attachment named {attachment_name}, found {len(matches)}")
    shutil.copy2(matches[0], assets_dir / output_name)
    print(f"Updated {assets_dir / output_name}")
