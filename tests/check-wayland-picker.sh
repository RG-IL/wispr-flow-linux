#!/usr/bin/env bash
# Record compositor geometry for the Wispr Flow pill and one open picker.
set -uo pipefail

if [[ $# != 1 || -z ${WAYLAND_DISPLAY:-} || -z ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
	echo 'Usage on native Hyprland: check-wayland-picker.sh <popup title>' >&2
	exit 2
fi

clients=$(hyprctl -j clients) || exit 1
report=$(jq -e --arg popup_title "$1" '
	def geometry: {title, at, size, monitor, workspace: .workspace.name};
	def separation($a; $as; $b; $bs):
		[0, $a - ($b + $bs), $b - ($a + $as)] | max;
	[.[] | select(.mapped and (.hidden | not) and (.xwayland | not))] as $windows
	| [$windows[] | select(.initialTitle == "Flow Status Indicator")] as $pills
	| if ($pills | length) != 1 then error("Expected one visible native status pill")
	  else $pills[0] as $pill
	  | [$windows[] | select(.pid == $pill.pid and .title == $popup_title
	                          and .address != $pill.address)] as $popups
	  | if ($popups | length) != 1 then error("Expected one visible native popup")
	    else {pill: ($pill | geometry), popup: ($popups[0] | geometry)}
	    end
	  end
	| .gap = [separation(.pill.at[0]; .pill.size[0]; .popup.at[0]; .popup.size[0]),
	          separation(.pill.at[1]; .pill.size[1]; .popup.at[1]; .popup.size[1])]
	| .near_pill = (.pill.monitor == .popup.monitor and (.gap | max) <= 64)
' <<< "$clients") || exit 1
printf '%s\n' "$report"
jq -e '.near_pill' <<< "$report" >/dev/null
