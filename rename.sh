#!/bin/bash
# Name a Hyprland workspace. The Named Workspaces bar widget saves every rename
# and adds the workspace number on the bar, so this only asks and renames.
#
#   rename.sh                      # prompt, focused workspace
#   rename.sh --id 3               # prompt, workspace 3
#   rename.sh [--id N] Browsing    # set the name directly
#   rename.sh [--id N] ""          # forget the name, back to the plain number
#   rename.sh --prompt "Text" ...  # prompt text (the widget passes a translated one)

set -euo pipefail
export LC_ALL=C.UTF-8 # count characters, not bytes, when shortening

MAX_LENGTH=40

id=""
prompt=""
while (( $# > 0 )); do
  case "$1" in
    --id) id="${2:-}"; shift 2 || shift ;;
    --prompt) prompt="${2:-}"; shift 2 || shift ;;
    --) shift; break ;;
    *) break ;;
  esac
done

[[ -n "$id" ]] || id=$(hyprctl activeworkspace -j | jq -r '.id')

if ! [[ "$id" =~ ^[1-9][0-9]*$ ]]; then
  echo "Not a regular workspace: ${id:-none}" >&2
  exit 1
fi

if (( $# > 0 )); then
  name="$*"
else
  slot=$(( (id - 1) % 10 + 1 ))
  (( slot == 10 )) && slot=0
  # Cancelling the prompt leaves the name unchanged.
  name=$(omarchy-menu-input "${prompt:-Name workspace $slot}") || exit 0
fi

# One line, trimmed, at most MAX_LENGTH characters.
name=${name//[$'\n\r\t']/ }
name="${name#"${name%%[![:space:]]*}"}"
name="${name%"${name##*[![:space:]]}"}"
name=${name:0:MAX_LENGTH}
name="${name%"${name##*[![:space:]]}"}"

# An empty name gives the workspace its number back, which forgets the name.
[[ -n "$name" ]] || name="$id"

# Escape for a Lua string literal.
lua_name=${name//\\/\\\\}
lua_name=${lua_name//\"/\\\"}

if hyprctl workspaces -j | jq -e --argjson id "$id" 'any(.[]; .id == $id)' >/dev/null; then
  hyprctl dispatch "hl.dsp.workspace.rename({ workspace = $id, name = \"$lua_name\" })" >/dev/null
else
  # Not created yet: the widget saves it and names the workspace on creation.
  omarchy-shell -q artbit.named-workspaces remember "$id" "$name"
fi
