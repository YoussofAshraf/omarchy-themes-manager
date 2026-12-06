#!/bin/bash
# Business rules of bin/remove-theme, bin/update-theme and bin/apply-theme,
# against a throwaway HOME, OMARCHY_PATH and fake omarchy commands.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
H=$work/home; O=$work/omarchy; B=$work/bin
mkdir -p "$H/.config/omarchy/themes" "$H/.local/state/omarchy/current" "$O/themes/nord" "$O/themes/tokyo" "$B" "$work/src"
T=$H/.config/omarchy/themes
mkdir -p "$T/mine" "$T/tokyo"                 # local theme; overlay on a built-in
git -q init "$T/gitty" 2>/dev/null || git init -q "$T/gitty"   # git theme without upstream
ln -s "$work/src" "$T/linked"                 # linked working copy
echo gitty > "$H/.local/state/omarchy/current/theme.name"    # active theme
for c in omarchy-theme-remove omarchy-theme-set omarchy-shell; do
  printf '#!/bin/bash\necho "%s $*" >> "%s/calls"\n' "$c" "$work" > "$B/$c"; chmod +x "$B/$c"
done
fail=0
expect() { # expect <exit> <pattern> <script> <arg>
  out=$(HOME=$H OMARCHY_PATH=$O PATH="$B:$PATH" "$here/bin/$3" "$4" 2>&1); code=$?
  if [[ $code != "$1" || $out != *"$2"* ]]; then echo "FAIL: $3 '$4' -> $code: $out"; fail=1; else echo "ok: $3 '$4' -> $code"; fi
}
expect 2 "Invalid"        remove-theme ""
expect 2 "Invalid"        remove-theme "../etc"
expect 2 "Invalid"        remove-theme "-rf"
expect 4 "not installed"  remove-theme "ghost"
expect 3 "active theme"   remove-theme "gitty"
expect 5 "linked"         remove-theme "linked"
expect 5 "built-in"       remove-theme "nord"
expect 5 "customizes"     remove-theme "tokyo"
expect 0 ""               remove-theme "mine"
grep -q "omarchy-theme-remove mine" "$work/calls" || { echo "FAIL: mine was not passed to omarchy-theme-remove"; fail=1; }
[[ $(grep -c omarchy-theme-remove "$work/calls") == 1 ]] || { echo "FAIL: a refused removal reached omarchy-theme-remove"; fail=1; }

expect 4 "not installed"  update-theme "ghost"
expect 5 "not installed from git" update-theme "nord"
expect 5 "linked"         update-theme "linked"
expect 6 "Could not update" update-theme "gitty"

expect 2 "Invalid"        apply-theme "a/b"
expect 4 "not installed"  apply-theme "ghost"
expect 0 ""               apply-theme "nord"
grep -q "omarchy-theme-set nord" "$work/calls" || { echo "FAIL: apply did not call omarchy-theme-set"; fail=1; }
exit $fail
