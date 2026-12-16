#!/bin/bash
# Projects: saved sets of workspace names to switch between.
#
#   projects.sh                # picker: load, save, update or delete a project
#   projects.sh list           # project names, one per line
#   projects.sh show <name>    # a project's names as JSON
#   projects.sh save <name>    # save the current names as a project
#   projects.sh load <name>    # name the workspaces as the project does
#   projects.sh delete <name>  # forget a project
#   projects.sh current        # the project loaded last, if any
#
# Loading replaces the current names: a workspace the project doesn't name
# goes back to its number. Projects are kept in
# ~/.config/artbit.named-workspaces/projects.json.

set -euo pipefail
export LC_ALL=C.UTF-8

here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/artbit.named-workspaces"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/artbit.named-workspaces"
projects="$config_dir/projects.json"
names="$state_dir/names.json"
current_file="$state_dir/current-project"

MAX_PROJECT_LENGTH=40

# --- Text ----------------------------------------------------------------

language=en
language_file="${OMARCHY_LANGUAGE_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/language}"
if [[ -f "$language_file" ]]; then
  read -r candidate < "$language_file" || true
  candidate=${candidate//[[:space:]]/}
  [[ "${candidate:-}" =~ ^[a-z]{2,3}(-[A-Za-z]{2})?$ ]] && language=$candidate
fi

# t <key> [args...]: the plugin's own catalog in the user's language, then
# the base language, then English, then the key; %1, %2... are filled in.
t() {
  local key="$1" text="" file
  shift
  for file in "$here/i18n/$language.json" "$here/i18n/${language%%-*}.json" "$here/i18n/en.json"; do
    [[ -f "$file" ]] || continue
    text=$(jq -r --arg k "$key" '.[$k] // empty | strings' "$file" 2>/dev/null) || text=""
    [[ -n "$text" ]] && break
  done
  [[ -n "$text" ]] || text="$key"
  local i=1 arg
  for arg in "$@"; do
    text=${text//"%$i"/$arg}
    i=$((i + 1))
  done
  printf '%s' "$text"
}

notify() {
  command -v notify-send >/dev/null && notify-send -a "Named Workspaces" "$1" "${2:-}" || true
}

fail() {
  echo "projects.sh: $*" >&2
  exit 1
}

# --- Storage -------------------------------------------------------------

read_projects() {
  if [[ ! -s "$projects" ]]; then
    echo '{}'
    return
  fi
  # A file that isn't a JSON object is never overwritten: it may hold names
  # someone cares about, so say so and stop.
  jq -e 'if type == "object" then . else error("not an object") end' "$projects" 2>/dev/null ||
    fail "$(t projects.unreadable "$projects")"
}

write_projects() {
  mkdir -p "$config_dir"
  local tmp
  tmp=$(mktemp "$config_dir/.projects.XXXXXX")
  printf '%s\n' "$1" > "$tmp"
  mv "$tmp" "$projects"
}

clean_project_name() {
  local name="$1"
  name=${name//[$'\n\r\t']/ }
  name="${name#"${name%%[![:space:]]*}"}"
  name="${name%"${name##*[![:space:]]}"}"
  name=${name:0:MAX_PROJECT_LENGTH}
  name="${name%"${name##*[![:space:]]}"}"
  printf '%s' "$name"
}

# The names in use now: saved names, overlaid with what Hyprland has (newer,
# if the bar wasn't running to save a rename).
current_names() {
  local saved='{}' live='{}'
  [[ -s "$names" ]] && saved=$(jq -c 'if type == "object" then . else {} end' "$names" 2>/dev/null || echo '{}')
  live=$(hyprctl workspaces -j 2>/dev/null |
    jq -c '[.[] | select(.id > 0) | {key: (.id | tostring), value: .name}] | from_entries' 2>/dev/null || echo '{}')
  jq -cn --argjson saved "$saved" --argjson live "$live" '
    ($saved + $live)
    | with_entries(select((.key | test("^[1-9][0-9]*$")) and (.value | type == "string")
                          and .value != "" and .value != .key))'
}

# "1 Browsing · 2 Coding", numbered as the bar numbers them.
summary() {
  jq -r 'to_entries
    | sort_by(.key | tonumber)
    | map(((((.key | tonumber) - 1) % 10 + 1) as $slot | (if $slot == 10 then 0 else $slot end | tostring)) + " " + .value)
    | join(" · ")' <<< "$1"
}

project_names() {
  read_projects | jq -r 'keys_unsorted[]'
}

require_project() {
  read_projects | jq -e --arg p "$1" 'has($p)' >/dev/null || fail "$(t projects.missing "$1")"
}

# --- Commands ------------------------------------------------------------

cmd_save() {
  local name all now
  name=$(clean_project_name "${1:-}")
  [[ -n "$name" ]] || fail "$(t projects.needName)"
  now=$(current_names)
  all=$(read_projects | jq --arg p "$name" --argjson n "$now" '.[$p] = $n')
  write_projects "$all"
  mkdir -p "$state_dir"
  printf '%s\n' "$name" > "$current_file"
  notify "$(t projects.saved "$name")" "$(summary "$now")"
}

cmd_load() {
  local name="${1:-}" want have ids id target
  require_project "$name"
  want=$(read_projects | jq -c --arg p "$name" '.[$p]
    | if type == "object" then . else {} end
    | with_entries(select((.key | test("^[1-9][0-9]*$")) and (.value | type == "string") and .value != ""))')
  have=$(current_names)

  # Every workspace named now or by the project: named as the project says,
  # or given its number back.
  ids=$(jq -rn --argjson a "$want" --argjson b "$have" '($a + $b) | keys[]' | sort -n)
  for id in $ids; do
    target=$(jq -r --arg id "$id" '.[$id] // $id' <<< "$want")
    [[ "$(jq -r --arg id "$id" '.[$id] // $id' <<< "$have")" == "$target" ]] && continue
    "$here/rename.sh" --id "$id" -- "$target"
  done

  mkdir -p "$state_dir"
  printf '%s\n' "$name" > "$current_file"
  notify "$(t projects.loaded "$name")" "$(summary "$want")"
}

cmd_delete() {
  local name="${1:-}" all
  require_project "$name"
  all=$(read_projects | jq --arg p "$name" 'del(.[$p])')
  write_projects "$all"
  if [[ -f "$current_file" && "$(cat "$current_file")" == "$name" ]]; then rm -f "$current_file"; fi
  notify "$(t projects.deleted "$name")"
}

cmd_current() {
  [[ -s "$current_file" ]] || return 0
  local name
  name=$(cat "$current_file")
  read_projects | jq -e --arg p "$name" 'has($p)' >/dev/null && printf '%s\n' "$name"
  return 0
}

# Options for omarchy-menu-select: "<glyph>\t<label>\t<subtext>".
project_rows() {
  read_projects | jq -r 'to_entries[] | [.key, (.value | tostring)] | @tsv' |
    while IFS=$'\t' read -r name _; do
      local names_json
      names_json=$(read_projects | jq -c --arg p "$name" '.[$p]')
      printf '󰉋\t%s\t%s\n' "$name" "$(summary "$names_json")"
    done
}

confirm() {
  local answer
  answer=$(omarchy-menu-select "$1" "$(t projects.yes)" "$(t projects.no)") || return 1
  [[ "$answer" == "$(t projects.yes)" ]]
}

cmd_menu() {
  local current save update delete rows choice selected=() name
  current=$(cmd_current)
  save="$(t projects.saveNew)"
  update="$(t projects.update "$current")"
  delete="$(t projects.deleteOne)"

  local options=()
  options+=("󰆓"$'\t'"$save")
  [[ -n "$current" ]] && options+=("󰑓"$'\t'"$update")
  mapfile -t rows < <(project_rows)
  options+=("${rows[@]}")
  (( ${#rows[@]} > 0 )) && options+=("󰆴"$'\t'"$delete")

  if [[ -n "$current" ]]; then
    selected=(--selected "$current"$'\t'"$(summary "$(read_projects | jq -c --arg p "$current" '.[$p]')")")
  fi

  choice=$(omarchy-menu-select "$(t projects.title)" "${options[@]}" -- --width 560 "${selected[@]}") || exit 0
  [[ -n "$choice" ]] || exit 0

  case "$choice" in
    "$save")
      name=$(omarchy-menu-input "$(t projects.namePrompt)") || exit 0
      name=$(clean_project_name "$name")
      [[ -n "$name" ]] || exit 0
      if read_projects | jq -e --arg p "$name" 'has($p)' >/dev/null; then
        confirm "$(t projects.replace "$name")" || exit 0
      fi
      cmd_save "$name"
      ;;
    "$update")
      cmd_save "$current"
      ;;
    "$delete")
      mapfile -t rows < <(project_rows)
      choice=$(omarchy-menu-select "$(t projects.deleteWhich)" "${rows[@]}" -- --width 560) || exit 0
      name=${choice%%$'\t'*}
      [[ -n "$name" ]] || exit 0
      confirm "$(t projects.deleteConfirm "$name")" || exit 0
      cmd_delete "$name"
      ;;
    *)
      # A project row returns "<name>\t<summary>".
      cmd_load "${choice%%$'\t'*}"
      ;;
  esac
}

command="${1:-menu}"
shift || true
case "$command" in
  menu) cmd_menu ;;
  list) project_names ;;
  show) require_project "${1:-}"; read_projects | jq --arg p "$1" '.[$p]' ;;
  save) cmd_save "$*" ;;
  load) cmd_load "$*" ;;
  delete) cmd_delete "$*" ;;
  current) cmd_current ;;
  -h | --help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) fail "unknown command: $command (try --help)" ;;
esac
