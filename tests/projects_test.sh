#!/bin/bash
# Tests for projects.sh, with hyprctl, the Omarchy menus, omarchy-shell and
# notify-send replaced by stubs. Hyprland's workspaces come from $STUB_WS;
# menu answers are taken in turn from $STUB_ANSWERS, one per line.
#
#   bash tests/projects_test.sh

set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script="$here/../projects.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/bin"
cat > "$work/bin/hyprctl" <<'EOF'
#!/bin/bash
case "$1" in
  activeworkspace) echo '{"id": 1}' ;;
  workspaces) cat "$STUB_WS" ;;
  dispatch) printf '%s\n' "$2" >> "$STUB_LOG" ;;
esac
EOF
# Each menu call takes the next answer; an empty line means "cancelled".
cat > "$work/bin/omarchy-menu-select" <<'EOF'
#!/bin/bash
printf 'SELECT %s\n' "$1" >> "$STUB_MENU_LOG"
shift
for arg in "$@"; do [[ $arg == "--" ]] && break; printf 'OPTION %s\n' "$arg" >> "$STUB_MENU_LOG"; done
answer=$(head -n1 "$STUB_ANSWERS"); sed -i '1d' "$STUB_ANSWERS"
[[ -n "$answer" ]] || exit 1
printf '%b' "$answer"
EOF
cat > "$work/bin/omarchy-menu-input" <<'EOF'
#!/bin/bash
printf 'INPUT %s\n' "$1" >> "$STUB_MENU_LOG"
answer=$(head -n1 "$STUB_ANSWERS"); sed -i '1d' "$STUB_ANSWERS"
[[ -n "$answer" ]] || exit 1
printf '%s' "$answer"
EOF
cat > "$work/bin/omarchy-shell" <<'EOF'
#!/bin/bash
printf 'IPC %s\n' "$*" >> "$STUB_LOG"
EOF
cat > "$work/bin/notify-send" <<'EOF'
#!/bin/bash
shift 2; printf 'NOTIFY %s | %s\n' "$1" "${2:-}" >> "$STUB_LOG"
EOF
chmod +x "$work/bin/"*

export PATH="$work/bin:$PATH"
export XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state"
export OMARCHY_LANGUAGE_FILE="$work/language"
export STUB_LOG="$work/log" STUB_MENU_LOG="$work/menu" STUB_WS="$work/ws.json" STUB_ANSWERS="$work/answers"
projects_file="$XDG_CONFIG_HOME/artbit.named-workspaces/projects.json"
names_file="$XDG_STATE_HOME/artbit.named-workspaces/names.json"

failures=0
check() {
  local description="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "ok   $description"
  else
    echo "FAIL $description"
    printf '     expected: %s\n' "$expected"
    printf '     actual:   %s\n' "$actual"
    failures=$((failures + 1))
  fi
}

reset() {
  rm -rf "$XDG_CONFIG_HOME" "$XDG_STATE_HOME" "$OMARCHY_LANGUAGE_FILE"
  mkdir -p "$XDG_STATE_HOME/artbit.named-workspaces"
  : > "$STUB_LOG"; : > "$STUB_MENU_LOG"; : > "$STUB_ANSWERS"
  echo '[{"id": 1, "name": "1"}, {"id": 2, "name": "2"}, {"id": 3, "name": "3"}, {"id": -98, "name": "special:x"}]' > "$STUB_WS"
}

rename() { printf 'hl.dsp.workspace.rename({ workspace = %s, name = "%s" })' "$1" "$2"; }
dispatches() { grep '^hl\.' "$STUB_LOG" | sort; }

# --- save ---
reset
echo '[{"id": 1, "name": "Browsing"}, {"id": 2, "name": "2"}, {"id": 3, "name": "Blender 3D"}, {"id": -98, "name": "special:x"}]' > "$STUB_WS"
echo '{"5": "Music"}' > "$names_file"
bash "$script" save "Game dev"
check "save takes live names and saved names of absent workspaces" \
  '{"1":"Browsing","3":"Blender 3D","5":"Music"}' "$(jq -cS '."Game dev"' "$projects_file")"
check "save marks the project current" "Game dev" "$(bash "$script" current)"
check "save notifies with the project and a summary" "NOTIFY Saved project “Game dev” | 1 Browsing · 3 Blender 3D · 5 Music" "$(grep NOTIFY "$STUB_LOG")"

echo '[{"id": 1, "name": "Browsing"}, {"id": 2, "name": "Coding"}]' > "$STUB_WS"
echo '{"5": "Old"}' > "$names_file"
bash "$script" save "Game dev"
check "save again overwrites the project" '{"1":"Browsing","2":"Coding","5":"Old"}' "$(jq -cS '."Game dev"' "$projects_file")"

bash "$script" save '  Web "work" / 🦊  '
check "project names keep quotes, slashes and emoji, trimmed" \
  "$(printf 'Game dev\nWeb "work" / 🦊')" "$(bash "$script" list)"

out=$(bash "$script" save "   " 2>&1); status=$?
check "blank project name is refused" "1:projects.sh: A project needs a name" "$status:$out"

# --- load ---
reset
echo '[{"id": 1, "name": "Browsing"}, {"id": 2, "name": "Chat"}, {"id": 3, "name": "3"}]' > "$STUB_WS"
echo '{"1": "Browsing", "2": "Chat", "7": "Later"}' > "$names_file"
mkdir -p "$(dirname "$projects_file")"
echo '{"Game dev": {"1": "Browsing", "3": "Blender 3D", "4": "Godot"}}' > "$projects_file"
bash "$script" load "Game dev"
check "load renames, resets and remembers as needed" \
  "$(printf '%s\n' "$(rename 2 2)" "$(rename 3 'Blender 3D')" | sort)" "$(dispatches)"
check "load saves names for workspaces not created yet, and forgets others" \
  "$(printf 'IPC -q artbit.named-workspaces remember 4 Godot\nIPC -q artbit.named-workspaces remember 7 7')" \
  "$(grep '^IPC' "$STUB_LOG")"
check "load leaves an already-right name alone" "" "$(grep 'workspace = 1,' "$STUB_LOG")"
check "load marks the project current" "Game dev" "$(bash "$script" current)"

out=$(bash "$script" load "Nope" 2>&1); status=$?
check "loading a missing project fails" "1:projects.sh: No project named “Nope”" "$status:$out"

# --- delete ---
echo '{"A": {"1": "x"}, "B": {"2": "y"}}' > "$projects_file"
echo "A" > "$XDG_STATE_HOME/artbit.named-workspaces/current-project"
bash "$script" delete A
check "delete removes only that project" '{"B":{"2":"y"}}' "$(jq -c . "$projects_file")"
check "deleting the current project clears current" "" "$(bash "$script" current)"

# --- broken file ---
echo '[1, 2, 3]' > "$projects_file"
out=$(bash "$script" save "X" 2>&1); status=$?
check "a projects file that isn't an object is not overwritten" "1:[1, 2, 3]" "$status:$(cat "$projects_file")"
echo 'not json' > "$projects_file"
bash "$script" save "X" >/dev/null 2>&1; status=$?
check "an unparseable projects file is not overwritten" "1:not json" "$status:$(cat "$projects_file")"

# --- menu ---
reset
echo '[{"id": 1, "name": "Browsing"}]' > "$STUB_WS"
printf '%s\n' "Save current names as a project…" "Writing" > "$STUB_ANSWERS"
bash "$script"
check "menu: save new asks for a name and saves" '{"1":"Browsing"}' "$(jq -c '.Writing' "$projects_file")"
check "menu: first menu offers only saving when there are no projects" \
  "$(printf 'SELECT Workspace projects\nOPTION 󰆓\tSave current names as a project…\nINPUT Project name')" "$(cat "$STUB_MENU_LOG")"

: > "$STUB_MENU_LOG"; : > "$STUB_LOG"
echo '[{"id": 1, "name": "Mail"}]' > "$STUB_WS"
printf '%s\n' "Save current names as a project…" "Writing" "No" > "$STUB_ANSWERS"
bash "$script"
check "menu: declining to replace keeps the project" '{"1":"Browsing"}' "$(jq -c '.Writing' "$projects_file")"

printf '%s\n' 'Update “Writing” with the current names' > "$STUB_ANSWERS"
bash "$script"
check "menu: update saves the current names into the current project" '{"1":"Mail"}' "$(jq -c '.Writing' "$projects_file")"

: > "$STUB_LOG"
echo '{"Writing": {"1": "Mail"}, "Music": {"2": "Spotify"}}' > "$projects_file"
printf '%s\n' 'Music\t2 Spotify' > "$STUB_ANSWERS"
bash "$script"
check "menu: picking a project loads it" "$(printf '%s\n' "$(rename 1 1)")" "$(dispatches)"
check "menu: …and remembers names of workspaces not created yet" "IPC -q artbit.named-workspaces remember 2 Spotify" "$(grep '^IPC' "$STUB_LOG")"

: > "$STUB_MENU_LOG"
printf '%s\n' "Delete a project…" 'Writing\t1 Mail' "Yes" > "$STUB_ANSWERS"
bash "$script"
check "menu: delete asks which and confirms" '{"Music":{"2":"Spotify"}}' "$(jq -c . "$projects_file")"
check "menu: lists projects with summaries" "$(printf 'OPTION 󰉋\tWriting\t1 Mail\nOPTION 󰉋\tMusic\t2 Spotify')" "$(grep -m2 'OPTION 󰉋' "$STUB_MENU_LOG")"

printf '\n' > "$STUB_ANSWERS"
bash "$script"; status=$?
check "menu: cancelling does nothing" "0:{\"Music\":{\"2\":\"Spotify\"}}" "$status:$(jq -c . "$projects_file")"

# --- translations ---
echo sr > "$OMARCHY_LANGUAGE_FILE"
out=$(bash "$script" load "Nope" 2>&1)
check "messages follow Omarchy's language" "projects.sh: Nema projekta „Nope”" "$out"
echo de > "$OMARCHY_LANGUAGE_FILE"
out=$(bash "$script" load "Nope" 2>&1)
check "a language without a catalog falls back to English" "projects.sh: No project named “Nope”" "$out"

echo
if (( failures )); then
  echo "$failures failed"
  exit 1
fi
echo "all passed"
