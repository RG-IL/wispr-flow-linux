#!/usr/bin/env bash
# Use both coordinates when the compositor provided the picker anchor.
set -euo pipefail

# shellcheck source=scripts/patches/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
patch_begin "WISPR_LINUX_PICKER_PLACEMENT" "${1:-}"

python3 - "$BUNDLE" "$MARKER" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8", errors="surrogateescape")
marker = sys.argv[2]
ident = r"[\w$]+"
quote = r"""["'`]"""
flag = "wisprPickerUsesCompositorPosition"

def inject(pattern, replacement, label):
    global source
    source, count = re.subn(pattern, replacement, source)
    if count != 1:
        sys.exit(f"ERROR: expected one context menu {label}, found {count}")

for channel in ("ShowAutoPolishPicker", "ShowFetchLinkPicker", "ShowShortcutJoinDrawer"):
    inject(
        rf"(\.{channel},(?P<p>{ident})=>\{{)(?=[^;]{{0,120}}\b(?P=p)\.screenX-window\.screenX)",
        lambda m: f"{m[1]}{flag}={m['p']}.{flag}===true;",
        channel,
    )

# The extension bubble renders separately and has the payload in scope.
inject(
    rf"(const (?P<x>{ident})=(?P<p>{ident})\.screenX-window\.screenX,"
    rf"(?P<y>{ident})=(?P=p)\.screenY-window\.screenY;[^;]{{0,200}}"
    rf"\.extensionContextMenuAnchor,style:{ident}\({ident},(?P=x),(?P=y))(?=\))",
    lambda m: f"{m[1]},undefined,{m['p']}.{flag}===true",
    "extension bubble placement",
)

inject(
    rf"(const {ident}=\((?P<edge>{ident}),(?P<x>{ident}),(?P<y>{ident}),(?P<width>{ident}))"
    rf"\)=>\{{(?=if\({quote}bottom{quote}===(?P=edge)\)\{{if\(null==(?P=x)\)return;)",
    lambda m: f"""{m[1]},useActual={flag})=>{{
/*{marker}*/
if (useActual && Number.isFinite({m['x']}) && Number.isFinite({m['y']})) {{
  const gap = 8;
  const center = {m['x']};
  const top = {m['y']};
  const halfWidth = ({m['width']} ?? 0) / 2 + gap;
  if ({m['edge']} === "bottom") {{
    return {{
      left: `clamp(${{halfWidth}}px, ${{center}}px, calc(100vw - ${{halfWidth}}px))`,
      bottom: `max(${{gap}}px, calc(100vh - ${{top}}px + ${{gap}}px))`
    }};
  }}
  return {m['edge']} === "right"
    ? {{ left: "auto", right: `max(${{gap}}px, calc(100vw - ${{center}}px + ${{gap}}px))`, top }}
    : {{ right: "auto", left: center + gap, top }};
}}
""",
    "dock placement function",
)

path.write_text(f"let {flag}=false;\n" + source, encoding="utf-8", errors="surrogateescape")
PY

patch_verify_marker
patch_finish "context menu uses both compositor anchor coordinates on Hyprland"
