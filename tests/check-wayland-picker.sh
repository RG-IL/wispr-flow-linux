#!/usr/bin/env bash
# Record compositor geometry for the Wispr Flow pill and one open picker.
set -uo pipefail

if [[ ( $# != 1 && $# != 5 ) ||
	-z ${WAYLAND_DISPLAY:-} || -z ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
	echo 'Usage: check-wayland-picker.sh <popup title> [local-x local-y width height]' >&2
	exit 2
fi

panel=null
if [[ $# == 5 ]]; then
	panel=$(jq -en --args '
		$ARGS.positional | map(tonumber)
		| select(.[2] > 0 and .[3] > 0)
	' -- "$2" "$3" "$4" "$5") || exit 2
fi

clients=$(hyprctl -j clients) || exit 1
report=$(jq -e --arg popup_title "$1" --argjson panel "$panel" '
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
	| if $panel != null then
	    .popup.at = [(.popup.at[0] + $panel[0]), (.popup.at[1] + $panel[1])]
	    | .popup.size = $panel[2:4]
	  elif .pill.at[0] >= .popup.at[0] and .pill.at[1] >= .popup.at[1]
	    and (.pill.at[0] + .pill.size[0] <= .popup.at[0] + .popup.size[0])
	    and (.pill.at[1] + .pill.size[1] <= .popup.at[1] + .popup.size[1])
	  then error("Popup window covers the pill. Supply the visible menu rectangle.")
	  else .
	  end
	| .gap = [separation(.pill.at[0]; .pill.size[0]; .popup.at[0]; .popup.size[0]),
	          separation(.pill.at[1]; .pill.size[1]; .popup.at[1]; .popup.size[1])]
	| .near_pill = (.pill.monitor == .popup.monitor and (.gap | max) <= 64)
' <<< "$clients") || exit 1
printf '%s\n' "$report"
jq -e '.near_pill' <<< "$report" >/dev/null
