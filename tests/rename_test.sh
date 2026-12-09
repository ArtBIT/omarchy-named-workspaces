#!/bin/bash
# Tests for rename.sh, with hyprctl, omarchy-menu-input and omarchy-shell
# replaced by stubs that record what they were asked to do.
#
#   bash tests/rename_test.sh

set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script="$here/../rename.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/bin"
cat > "$work/bin/hyprctl" <<'EOF'
#!/bin/bash
case "$1" in
  activeworkspace) echo '{"id": 2}' ;;
  workspaces) echo '[{"id": 1}, {"id": 2}, {"id": 12}]' ;;
  dispatch) printf '%s\n' "$2" >> "$STUB_LOG" ;;
esac
EOF
cat > "$work/bin/omarchy-menu-input" <<'EOF'
#!/bin/bash
printf 'PROMPT %s\n' "$1" >> "$STUB_LOG"
[[ -n "${STUB_INPUT+x}" ]] || exit 1
printf '%s' "$STUB_INPUT"
EOF
cat > "$work/bin/omarchy-shell" <<'EOF'
#!/bin/bash
printf 'IPC %s\n' "$*" >> "$STUB_LOG"
EOF
chmod +x "$work/bin/"*
export PATH="$work/bin:$PATH" STUB_LOG="$work/log"

failures=0

# run <description> <expected log> -- <rename.sh args...>
run() {
  local description="$1" expected="$2"
  shift 3
  : > "$STUB_LOG"
  bash "$script" "$@" 2>/dev/null
  local actual
  actual=$(cat "$STUB_LOG")
  if [[ "$actual" == "$expected" ]]; then
    echo "ok   $description"
  else
    echo "FAIL $description"
    echo "     expected: $expected"
    echo "     actual:   $actual"
    failures=$((failures + 1))
  fi
}

rename() { printf 'hl.dsp.workspace.rename({ workspace = %s, name = "%s" })' "$1" "$2"; }

run "plain name, focused workspace" "$(rename 2 Browsing)" -- Browsing
run "explicit id" "$(rename 12 Code)" -- --id 12 Code
run "words are joined" "$(rename 1 'Coo Coo')" -- --id 1 Coo Coo
run "quotes and backslashes are escaped for Lua" "$(rename 1 'say \"hi\" \\ bye')" -- --id 1 'say "hi" \ bye'
run "Lua injection stays inside the string" "$(rename 1 '\"}) os.exit() --')" -- --id 1 '"}) os.exit() --'
run "newlines and tabs become spaces" "$(rename 1 'a b c')" -- --id 1 $'a\nb\tc'
run "surrounding space is trimmed" "$(rename 1 'Mail')" -- --id 1 '   Mail  '
run "markup is passed through as text" "$(rename 1 '<img src=x>')" -- --id 1 '<img src=x>'
run "empty name resets to the number" "$(rename 1 1)" -- --id 1 ""
run "blank name resets to the number" "$(rename 1 1)" -- --id 1 "   "

long_cyrillic=$(printf 'ж%.0s' {1..50})
run "long Cyrillic is cut to 40 characters, not bytes" "$(rename 1 "$(printf 'ж%.0s' {1..40})")" -- --id 1 "$long_cyrillic"
long_emoji=$(printf '🦊%.0s' {1..45})
run "long emoji is cut to 40 characters, not bytes" "$(rename 1 "$(printf '🦊%.0s' {1..40})")" -- --id 1 "$long_emoji"
run "no trailing space left after cutting" "$(rename 1 "$(printf 'a%.0s' {1..39})")" -- --id 1 "$(printf 'a%.0s' {1..39}) bcdef"

run "workspace not created yet is remembered" "IPC -q artbit.named-workspaces remember 7 Later" -- --id 7 Later

STUB_INPUT="Prompted" run "prompt shows the bar number" "$(printf 'PROMPT Name workspace 2\n'; rename 2 Prompted)" --
STUB_INPUT="X" run "tenth slot prompts as 0" "$(printf 'PROMPT Name workspace 0\n')$(printf '\nIPC -q artbit.named-workspaces remember 10 X')" -- --id 10
STUB_INPUT="Y" run "second monitor block numbers from 1" "$(printf 'PROMPT Name workspace 2\n'; rename 12 Y)" -- --id 12
STUB_INPUT="Z" run "prompt text can be passed in" "$(printf 'PROMPT Imenuj 2\n'; rename 2 Z)" -- --prompt "Imenuj 2"
run "cancelled prompt changes nothing" "PROMPT Name workspace 2" --

run "non-numeric id is refused" "" -- --id abc Name
run "zero id is refused" "" -- --id 0 Name
run "special workspace id is refused" "" -- --id -98 Name

echo
if (( failures )); then
  echo "$failures failed"
  exit 1
fi
echo "all passed"
