#!/usr/bin/env bash
# Include the status renderer's screen origin with its picker requests.
set -euo pipefail

# shellcheck source=scripts/patches/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
patch_begin "WISPR_LINUX_PICKER_ORIGIN" "${1:-}"

python3 - "$BUNDLE" "$MARKER" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8", errors="surrogateescape")
marker = sys.argv[2]
identifier = r"[\w$]+"
channels = (
    "ShowAutoPolishPicker", "ShowFetchLinkPicker",
    "ShowExtensionContextMenu", "ShowShortcutJoinDrawer",
)

for channel in channels:
    if channel == "ShowExtensionContextMenu":
        pattern = rf"(\.{channel},!1,)({identifier})(?=\))"
        replacement = rf"\1/*{marker}*/{{...\2,wisprStatusOrigin:{{x:window.screenX,y:window.screenY}}}}"
    else:
        pattern = rf"(\.{channel},![01],\{{)(?=screenX:)"
        replacement = rf"\1/*{marker}*/wisprStatusOrigin:{{x:window.screenX,y:window.screenY}},"
    source, count = re.subn(pattern, replacement, source)
    if count != 1:
        sys.exit(f"ERROR: expected one status renderer {channel} call, found {count}")

path.write_text(source, encoding="utf-8", errors="surrogateescape")
PY

patch_verify_marker
patch_finish "status renderer includes its screen origin in picker requests"
