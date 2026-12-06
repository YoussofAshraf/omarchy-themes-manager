#!/bin/bash
# bin/install-theme must refuse bad URLs and never replace an existing theme
# folder. Runs against a throwaway HOME with a fake omarchy-theme-install.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home/.config/omarchy/themes/mine" "$work/bin"
echo keep > "$work/home/.config/omarchy/themes/mine/colors.toml"
printf '#!/bin/bash\necho "installer called with $1"\n' > "$work/bin/omarchy-theme-install"
chmod +x "$work/bin/omarchy-theme-install"
fail=0
run() { HOME="$work/home" PATH="$work/bin:$PATH" "$here/bin/install-theme" "$@" 2>&1; }
expect() { # expect <exit> <pattern> <url>
  out=$(run "$3"); code=$?
  if [[ $code != "$1" || $out != *"$2"* ]]; then echo "FAIL: $3 -> $code: $out"; fail=1; else echo "ok: $3"; fi
}
expect 2 "Not a supported" "http://github.com/a/omarchy-x-theme"
expect 2 "Not a supported" "https://evil.example/a/omarchy-x-theme"
expect 2 "Not a supported" "https://github.com/a/b;rm -rf ~"
expect 2 "Not a supported" "--upload-pack=touch /tmp/x"
expect 2 "usable theme name" "https://github.com/a/.hidden"
expect 3 "already installed" "https://github.com/a/omarchy-mine-theme"
expect 3 "already installed" "https://github.com/a/MINE"
expect 0 "installer called" "https://github.com/a/Omarchy-MINE"
expect 0 "installer called with https://github.com/a/omarchy-new-theme" "https://github.com/a/omarchy-new-theme"
[[ $(cat "$work/home/.config/omarchy/themes/mine/colors.toml") == keep ]] || { echo "FAIL: existing theme was touched"; fail=1; }
exit $fail
