#!/usr/bin/env bash
#===============================================================================
# write-installer-pin.sh -- rewrite scripts/setup/installer-pin.sh from a
# resolver result.
#
# Reads resolve-installer-url.sh's KEY=VALUE output on stdin (URL=, VERSION=,
# SHA256=), validates every field, and rewrites the three pin lines in place.
# Nothing is written unless all three values pass, so a half-resolved manifest
# (say, one that dropped its sha256) can never leave the pin internally
# inconsistent. Prints one "old -> new" line per field to stderr.
#
#   scripts/setup/resolve-installer-url.sh | scripts/setup/write-installer-pin.sh
#
# Usage:   write-installer-pin.sh [--pin <file>] < resolved.txt
#   --pin   the pin file to rewrite (default: installer-pin.sh beside this
#           script)
#
# Exit 0 when the pin holds the resolved values afterwards (including the
# no-op case); 1 on a bad or missing field, an unwritable pin, or a rewrite
# that did not take. Standalone -- it sources nothing.
#===============================================================================
set -uo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
pin_file="$script_dir/installer-pin.sh"

log() { printf '%s\n' "$*" >&2; }
die() { printf 'write-installer-pin: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
	case "$1" in
		--pin)
			[[ -n ${2:-} ]] || die '--pin needs a value'
			pin_file="$2"; shift 2 ;;
		-h|--help)
			grep '^#' "$0" | sed 's/^# \?//'; exit 0 ;;
		*)
			die "unknown argument: $1" ;;
	esac
done

[[ -f $pin_file && -w $pin_file ]] || die "pin file not writable: ${pin_file}"

# --- parse stdin -------------------------------------------------------------
# One KEY=VALUE per line; a repeated key keeps the last value. Unknown keys are
# ignored so the resolver can grow new fields without breaking the writer.
url='' version='' sha256=''
while IFS= read -r line; do
	case "$line" in
		URL=*)     url="${line#URL=}" ;;
		VERSION=*) version="${line#VERSION=}" ;;
		SHA256=*)  sha256="${line#SHA256=}" ;;
	esac
done

# --- validate ----------------------------------------------------------------
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
	|| die "VERSION is not x.y.z: '${version}'"
[[ $url =~ ^https://[^[:space:]\'\"]+$ ]] \
	|| die "URL is not a bare https URL: '${url}'"
[[ $url == *"Setup-v${version}.exe" ]] \
	|| die "URL does not name Setup-v${version}.exe: '${url}'"
[[ $sha256 =~ ^[0-9a-f]{64}$ ]] \
	|| die "SHA256 is not a 64-hex digest: '${sha256}'"

# --- rewrite -----------------------------------------------------------------
# Each pin line is anchored on ^NAME= so a comment mentioning the name is never
# touched. Read the old values first so the log shows the move.
pin_value() { sed -nE "s/^$1='([^']*)'$/\1/p" "$2"; }
old_version=$(pin_value WISPR_VERSION "$pin_file")
old_url=$(pin_value WISPR_INSTALLER_URL "$pin_file")
old_sha256=$(pin_value WISPR_INSTALLER_SHA256 "$pin_file")

for field in WISPR_VERSION WISPR_INSTALLER_URL WISPR_INSTALLER_SHA256; do
	[[ $(grep -c "^$field=" "$pin_file") == 1 &&
		-n $(pin_value "$field" "$pin_file") ]] \
		|| die "expected exactly one valid $field line in $pin_file"
done

tmp=$(mktemp -- "${pin_file}.XXXXXX") || die 'cannot stage the pin'
trap 'rm -f -- "$tmp"' EXIT
chmod --reference="$pin_file" "$tmp" || die 'cannot set staged pin mode'
while IFS= read -r line || [[ -n $line ]]; do
	case "$line" in
		WISPR_VERSION=*) printf "WISPR_VERSION='%s'\n" "$version" ;;
		WISPR_INSTALLER_URL=*) printf "WISPR_INSTALLER_URL='%s'\n" "$url" ;;
		WISPR_INSTALLER_SHA256=*) printf "WISPR_INSTALLER_SHA256='%s'\n" "$sha256" ;;
		*) printf '%s\n' "$line" ;;
	esac || die 'cannot write staged pin'
done < "$pin_file" > "$tmp" || die 'cannot open staged pin'

[[ $(pin_value WISPR_VERSION "$tmp") == "$version" ]] \
	|| die 'WISPR_VERSION did not take'
[[ $(pin_value WISPR_INSTALLER_URL "$tmp") == "$url" ]] \
	|| die 'WISPR_INSTALLER_URL did not take'
[[ $(pin_value WISPR_INSTALLER_SHA256 "$tmp") == "$sha256" ]] \
	|| die 'WISPR_INSTALLER_SHA256 did not take'
mv -fT -- "$tmp" "$pin_file" || die "cannot replace $pin_file"

log "WISPR_VERSION:          ${old_version} -> ${version}"
log "WISPR_INSTALLER_URL:    ${old_url} -> ${url}"
log "WISPR_INSTALLER_SHA256: ${old_sha256} -> ${sha256}"
