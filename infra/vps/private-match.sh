#!/usr/bin/env bash
# Decide whether a session directory is in the private inclusion set.
#
#   private-match.sh <dir> [inclusion-file]
#
# Exit 0 when the directory is included, 1 when it is not, 2 on bad input.
# A directory matches an entry when it equals the entry or lies below it, so a
# session in a project subdirectory survives with its project. Trailing slashes
# are ignored on both sides. Blank lines and lines starting with "#" are skipped.
#
# An entry may end with the marker "#exact" to match that directory only, never
# its subdirectories. That is how a parent whose children are decided
# individually is expressed, e.g. the DEV root next to each private project.
#   /home/stefan/DEV #exact
#   /home/stefan/DEV/NBA-Scout
set -uo pipefail

dir=${1:-}
inclusion=${2:-$(dirname -- "${BASH_SOURCE[0]}")/private-dirs.txt}

if [ -z "$dir" ] || [ ! -f "$inclusion" ]; then
  printf 'usage: %s <directory> [inclusion-file]\n' "$0" >&2
  exit 2
fi

# normalise: strip trailing slashes (but keep a lone "/")
clean=${dir%/}
[ -z "$clean" ] && clean=/

while IFS= read -r entry || [ -n "$entry" ]; do
  case "$entry" in
    '' | '#'*) continue ;;
  esac
  exact=false
  case "$entry" in
    *' #exact') exact=true; entry=${entry%' #exact'} ;;
  esac
  candidate=${entry%/}
  [ -z "$candidate" ] && candidate=/
  if [ "$clean" = "$candidate" ]; then
    exit 0
  fi
  $exact && continue
  # prefix match on a path boundary, never a bare string prefix
  case "$clean" in
    "$candidate"/*) exit 0 ;;
  esac
done <"$inclusion"

exit 1
