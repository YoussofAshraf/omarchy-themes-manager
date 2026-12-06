# Shared business rules for the helper scripts. Sourced, not run.
#
# Exit codes (the panel turns each into a message):
#   2  invalid input        3  conflict (already installed / active theme)
#   4  theme not found      5  protected (built-in or linked theme)
#   6  network or git failure

USER_THEMES="$HOME/.config/omarchy/themes"
STOCK_THEMES="${OMARCHY_PATH:-/usr/share/omarchy}/themes"

fail() { echo "$2" >&2; exit "$1"; }

current_theme() { cat "$HOME/.local/state/omarchy/current/theme.name" 2>/dev/null || true; }

# A theme name that is safe to use as one path component and one argument.
require_slug() {
  local slug=$1
  if [[ -z $slug || ${#slug} -gt 100 || $slug == .* || $slug == -* || $slug == */* || $slug == *$'\n'* ]]; then
    fail 2 "Invalid theme name"
  fi
}

require_exists() {
  [[ -e $USER_THEMES/$1 || -e $STOCK_THEMES/$1 ]] || fail 4 "Theme '$1' is not installed"
}
