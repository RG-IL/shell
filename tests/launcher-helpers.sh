#!/usr/bin/env bash
# Exercise desktop shortcut installation without invoking the live shell.
set -euo pipefail
bin=$(cd "$(dirname "$0")/../assets/menu/bin" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/.config" XDG_DATA_HOME="$tmp/.local/share"
export XDG_RUNTIME_DIR="$tmp/run" XDG_CACHE_HOME="$tmp/cache" PATH="$tmp/bin:$PATH"
mkdir -p "$tmp/bin" "$XDG_RUNTIME_DIR"
for tool in qs systemd-run; do ln -s /usr/bin/true "$tmp/bin/$tool"; done
apps="$XDG_DATA_HOME/applications"
"$bin/menu-webapp-install" Review 'https://example.org/one%20two?a=1&b=2' firefox
grep -Fq '"https://example.org/one%%20two?a=1&b=2"' "$apps/Review.desktop"
"$bin/menu-tui-install" Tool "bash -c 'echo one; echo two'" utilities-terminal
desktop-file-validate "$apps/"*.desktop
echo original > "$apps/Other.desktop"
for kind in tui webapp; do
    if "$bin/menu-$kind-install" Other https://example.org firefox </dev/null; then exit 1; fi
    grep -qx original "$apps/Other.desktop"
done
cat > "$tmp/bin/cliphist" <<'FAKE'
#!/bin/bash
printf 'image'
exit "${FAIL:-0}"
FAKE
printf '#!/bin/bash\necho "$1" >"$HOME/opened"\n' > "$tmp/bin/xdg-open"
chmod +x "$tmp/bin/"{cliphist,xdg-open}
if FAIL=1 "$bin/menu-clipboard-image" open 1 png; then exit 1; fi
[[ ! -e $HOME/opened ]]
"$bin/menu-clipboard-image" open 1 png
file=$(<"$HOME/opened")
[[ $(stat -c %a "$file") == 600 ]]
touch -d '2 hours ago' "$file"
"$bin/menu-clipboard-image" create >/dev/null
[[ ! -e $file ]]
echo 'Launcher helper tests passed'
