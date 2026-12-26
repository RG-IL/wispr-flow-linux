#!/usr/bin/env bash
#===============================================================================
# linux-status-picker-anchor.sh -- anchor the pickers the status pill opens at
# the pill's real screen position under native Wayland, in the Wispr Flow main
# bundle (.webpack/main/index.js).
#
# WHY THIS PATCH EXISTS
# ----------------------
# The renderer sends coordinates relative to its own idea of the status
# window's origin. On native Wayland, Electron can report the position it
# requested instead of where the compositor mapped the window. Hyprland
# exposes the actual position through hyprctl. Translate the request by the
# difference between those coordinate spaces, and reverse that transform for
# DidHide. Keep the Electron bounds fallback for other Wayland compositors.
#
# The status renderer patch adds the origin to the four picker requests.
# The anchors below require one of each forward and two DidHide senders.
#
# Usage: linux-status-picker-anchor.sh <path-to-.webpack/main/index.js>
#===============================================================================
set -euo pipefail

# shellcheck source=scripts/patches/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
patch_begin "WISPR_LINUX_PICKER_ANCHOR" "${1:-}"

python3 - "$BUNDLE" "$MARKER" "$PATCH_LIB_DIR/linux-picker-geometry.js" <<'PY'
import io, re, sys

path, marker, geometry = sys.argv[1:]
with io.open(path, "r", encoding="utf-8", errors="surrogateescape") as f:
	src = f.read()

Q = r'[`"\']'
ID = r'[\w$]+'
# The IPC send helper: `(0,g.Bn)(` today, a bare `Bn(` after a bundler swap.
CALLEE = (r'(?:\(0,' + ID + r'(?:\.' + ID + r')*\)|'
	+ ID + r'(?:\.' + ID + r')*)')
# `A.RA.contextMenuWindow,d.qM.<channel>,`: registry captured, enum spanned.
def fwd(window, channel):
	return (CALLEE + r'\((?P<reg>' + ID + r'(?:\.' + ID + r')*)\.' + window
		+ r',' + ID + r'\.' + ID + r'\.' + channel + r',')
NO_ARROW = r'(?:(?!=>)[^;])'

sites = [
	("A auto-polish picker", 1, "in", re.compile(
		r'\.ShowAutoPolishPicker,!1,(?P<p>' + ID + r')=>\{[^{}]{0,200}?'
		+ Q + r'Showing auto polish picker' + Q + r'[^{}]{0,200}?'
		+ fwd('contextMenuWindow', 'ShowAutoPolishPicker')
		+ r'(?P<arg>(?P=p))\)')),
	("B fetch-link picker", 1, "in", re.compile(
		r'\.ShowFetchLinkPicker,!1,(?P<p>' + ID + r')=>\{[^{}]{0,300}?'
		+ fwd('contextMenuWindow', 'ShowFetchLinkPicker')
		+ r'(?P<arg>(?P=p))\)')),
	("C extension bubble menu", 1, "in", re.compile(
		r'\.ShowExtensionContextMenu,!1,(?P<p>' + ID + r')=>\{'
		+ NO_ARROW + r'{0,300}?' + Q + r'Showing extension context menu' + Q
		+ NO_ARROW + r'{0,300}?'
		+ fwd('contextMenuWindow', 'ShowExtensionContextMenu')
		+ r'(?P<arg>(?P=p))\)')),
	# The drawer forwards from a queueMicrotask(async ...) body after the
	# calendar lookup: 149 characters past the log line on 1.6.957, 469 on
	# 1.6.1209 and 1.6.1264 (the lookup grew). The budget leaves room for the
	# body to grow again; the forward's own channel name keeps it from
	# reaching a neighbouring handler, and the count is asserted.
	("D shortcut-join drawer", 1, "in", re.compile(
		r'\.ShowShortcutJoinDrawer,!0,' + ID + r'=>[^;]{0,300}?'
		+ Q + r'Showing shortcut join drawer' + Q + r'[\s\S]{0,1000}?'
		+ fwd('contextMenuWindow', 'ShowShortcutJoinDrawer')
		+ r'\{\.\.\.(?P<arg>' + ID + r'),')),
	("E DidHide cursor point", 2, "out", re.compile(
		fwd('statusWindow', 'DidHide') + r'\{cursorScreenPoint:'
		+ r'(?P<arg>' + ID + r'\.screen\.getCursorScreenPoint\(\))\}')),
]

found = []
for label, expected, _, rx in sites:
	ms = list(rx.finditer(src))
	if len(ms) != expected:
		sys.exit(
			f"ERROR: expected exactly {expected} '{label}' site(s), found "
			f"{len(ms)}. Bundle layout may have changed; re-audit the status "
			f"renderer's window.screenX sites and their main handlers "
			f"(see this script's header) before patching.")
	found.append(ms)

GATE = ('"linux"===process.platform&&!!process.env.WAYLAND_DISPLAY'
	'&&"x11"!==require("electron").app.commandLine'
	'.getSwitchValue("ozone-platform")')

def wrap(direction, reg, arg):
	win = reg + '.statusWindow'
	window = GATE + '&&!' + win + '?.isDestroyed?.()&&' + win
	method = 'toPicker' if direction == 'in' else 'toStatus'
	return f'/*{marker}*/(wisprPickerGeometry.{method}({arg},{window}))'

# Splice right to left so earlier offsets stay valid.
edits = []
for (label, _, direction, _), ms in zip(sites, found):
	for m in ms:
		edits.append((m.start("arg"), m.end("arg"),
			wrap(direction, m.group("reg"), m.group("arg"))))
edits.sort(reverse=True)
for start, end, text in edits:
	src = src[:start] + text + src[end:]

with io.open(path, "w", encoding="utf-8", errors="surrogateescape") as f:
	with io.open(geometry, "r", encoding="utf-8") as helper:
		f.write(helper.read())
	f.write(src)
print(f"Patched: status-window offset applied at {len(edits)} site(s) "
      f"(4 picker forwards, 2 DidHide cursor points).")
PY

# --- Verify the result --------------------------------------------------------
patch_verify_marker
patch_expect_shape -qF "WISPR_LINUX_PICKER_ANCHOR*/(wisprPickerGeometry." -- \
	"picker-anchor wrapper not found after patching."

patch_finish "status pickers anchored at the pill on Wayland in $BUNDLE"
