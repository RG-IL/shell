#!/usr/bin/env bash
# Exercise desktop shortcut installation without invoking the live shell.
set -euo pipefail
bin=$(cd "$(dirname "$0")/../assets/menu/bin" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/.config" XDG_DATA_HOME="$tmp/custom data"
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
# A failing decoder may have already written a partial entry.
printf '#!/bin/bash\ncat >"$HOME/copied"\n' > "$tmp/bin/wl-copy"
chmod +x "$tmp/bin/wl-copy"
echo original > "$HOME/copied"
if FAIL=1 "$bin/menu-clipboard-image" restore 2; then exit 1; fi
grep -qx original "$HOME/copied"
"$bin/menu-clipboard-image" restore 2
[[ $(<"$HOME/copied") == image ]]
printf '#!/bin/bash\nprintf "%%s" "$FULL_URL"\n' > "$tmp/bin/cliphist"
export FULL_URL="https://example.org/$(printf '%0300d' 1)?key=123"
"$bin/menu-clipboard-image" url 3
[[ $(<"$HOME/opened") == "$FULL_URL" ]]
if FULL_URL=file:///tmp/example "$bin/menu-clipboard-image" url 3; then exit 1; fi

# Preserve both the terminal path and an argument with spaces.
printf '#!/bin/bash\nprintf "%%s\\n" "$@"\n' > "$tmp/bin/test terminal"
chmod +x "$tmp/bin/test terminal"
args=$(CAELESTIA_TERMINAL_ARGS="$tmp/bin/test terminal"$'\x1fMy profile' "$bin/menu-term-exec" -- true)
[[ $args == $'My profile\n-e\ntrue' ]]

# Fail every fetch, even after writing junk. No private link goes to an icon service.
cat > "$tmp/bin/curl" <<'FAKE'
#!/bin/bash
echo "$*" >> "$HOME/requests"
while (( $# )); do
    if [[ $1 == -o ]]; then echo junk > "$2"; break; fi
    shift
done
exit 1
FAKE
chmod +x "$tmp/bin/curl"
icons="$XDG_DATA_HOME/icons/hicolor/256x256/apps"
echo original > "$icons/example.png"
if "$bin/menu-webapp-install" Example 'https://example.org/path?private=yes' ''; then exit 1; fi
grep -qx original "$icons/example.png"
grep -q 'https://example.org/favicon.ico' "$HOME/requests"
if grep -q 'google.com' "$HOME/requests"; then exit 1; fi
"$bin/menu-webapp-install" Custom https://example.org firefox "firefox --private-window"
grep -Fxq 'X-Caelestia-Menu-Launcher=webapp' "$apps/Custom.desktop"

# Even a successful HTTP response can contain HTML instead of an icon.
sed -i 's/^exit 1$/exit 0/' "$tmp/bin/curl"
ln -s /usr/bin/true "$tmp/bin/menu-show-logo"
magick -size 4x4 xc:red "$tmp/sample.png"
for kind in tui webapp; do
    if "$bin/menu-$kind-install" Example https://example.org https://example.org/icon; then exit 1; fi
    grep -qx original "$icons/example.png"
    [[ ! -e "$apps/Example.desktop" ]]
    "$bin/menu-$kind-install" Example https://example.org "$tmp/sample.png"
    icon=$(sed -n 's/^Icon=//p' "$apps/Example.desktop")
    [[ -s "$icons/$icon.png" && $icon == caelestia-menu-* ]]
    "$bin/menu-$kind-remove" Example
    [[ ! -e "$icons/$icon.png" && ! -e "$apps/Example.desktop" ]]
done
[[ ! -e "$HOME/.local/share/applications" ]]

# A page redirect changes the base URL. Never interpret discovered paths as local files.
(
    cd "$tmp"
    mkdir assets
    cp sample.png assets/icon.png
    cat > "$tmp/bin/curl" <<'FAKE'
#!/bin/bash
url=${!#}
while [[ $1 != -o ]]; do shift; done
case "$url" in
    https://example.org/start)
        printf '<link href="%s" rel="apple-touch-icon">' "$HREF" > "$2"
        printf 'https://cdn.example.org/sub/index.html' ;;
    https://cdn.example.org/sub/assets/icon.png)
        cp "$HOME/sample.png" "$2"
        touch "$HOME/remote-icon" ;;
    *) exit 1 ;;
esac
FAKE
    HREF=assets/icon.png "$bin/menu-webapp-install" Nested https://example.org/start ''
    test -f "$HOME/remote-icon"
    if HREF="file://$tmp/sample.png" "$bin/menu-webapp-install" Local https://example.org/start '' 2>/dev/null; then exit 1; fi
    test ! -e "$apps/Local.desktop"
    mkdir minimal
    ln -s /usr/bin/dirname minimal/dirname
    for kind in webapp tui; do
        if PATH="$tmp/minimal" "$bin/menu-$kind-install" >error 2>&1; then exit 1; fi
        grep -q ImageMagick error
    done
)

# Exercise package selection and decimal timers without granting privileges.
printf '#!/bin/bash\n[[ $1 == -Q ]] && echo "native 1.0"\n' > "$tmp/bin/pacman"
printf '#!/bin/bash\necho "$*" > "$HOME/remove"\n' > "$tmp/bin/sudo"
chmod +x "$tmp/bin/"{pacman,sudo}
printf '#!/bin/bash\ncat\n' > "$tmp/bin/fzf"
chmod +x "$tmp/bin/fzf"
"$bin/menu-pkg-remove"
grep -Fxq 'pacman -Rns -- native' "$HOME/remove"
ln -sf /usr/bin/true "$tmp/bin/notify-send"
"$bin/menu-reminder" 08
"$bin/menu-reminder" 010
test -f "$(echo "$XDG_RUNTIME_DIR"/caelestia-menu-reminders/*-480s-*.meta)"
test -f "$(echo "$XDG_RUNTIME_DIR"/caelestia-menu-reminders/*-600s-*.meta)"

# A connected network can lack a default route.
ln -s /usr/bin/false "$tmp/bin/ip"
cat > "$tmp/bin/nmcli" <<'FAKE'
#!/bin/bash
case "$*" in
  *device\ status*) echo 'wifi0:wifi:connected' ;;
  *GENERAL.CON-UUID*) echo uuid ;;
  *) printf 'Test network\nnone\n\nno\n\n' ;;
esac
FAKE
chmod +x "$tmp/bin/nmcli"
"$bin/menu-network-qr" --meta > "$HOME/matrix"
grep -Fxq $'meta\twifi0\tnopass\tTest network' "$HOME/matrix"

# Endpoint discovery succeeds, then every worker fails.
rm "$tmp/bin/ip"
printf '#!/bin/bash\necho "default dev lo"\n' > "$tmp/bin/ip"
cat > "$tmp/bin/curl" <<'FAKE'
#!/bin/bash
if [[ $* == *api.fast.com* ]]; then
    echo '{"targets":[{"url":"https://example.org/download"}]}'
else
    exit 1
fi
FAKE
chmod +x "$tmp/bin/ip"
if "$bin/menu-network-speedtest" down 2 > "$HOME/samples" 2> "$HOME/errors"; then exit 1; fi
grep -q 'All speed test connections failed' "$HOME/errors"
[[ ! -s $HOME/samples ]]

cat > "$tmp/bin/hyprctl" <<'FAKE'
#!/bin/bash
case $1 in
    devices) echo 'active keymap: English' ;;
    binds) printf 'bind\n\tmodmask: 64\n\tkey: B\n\tkeycode: 0\n\tdescription: Browser, work\n\tdispatcher: exec\n\targ: foo a,b\nbind\n\tmodmask: 64\n\tkey: L\n\tkeycode: 0\n\tdescription: Lock screen\n\tdispatcher: function: 0xabc\n\targ: 45\n' ;;
esac
FAKE
chmod +x "$tmp/bin/hyprctl"
"$bin/menu-keybindings" --records > "$HOME/bindings"
grep -Fq $'Browser, work\texec\tfoo a,b' "$HOME/bindings"
grep -Fq $'Lock screen\treference' "$HOME/bindings"
if grep -q '0xabc' "$HOME/bindings"; then exit 1; fi
# Wait for the specific request and propagate a rejected route as a failure.
rm "$tmp/bin/qs"
cat > "$tmp/bin/qs" <<'FAKE'
#!/bin/bash
case "$6:$7" in
    open:setup) echo pending:12 ;;
    openResult:12) echo "$FINAL" ;;
    *) exit 1 ;;
esac
FAKE
chmod +x "$tmp/bin/qs"
[[ $(FINAL=ok "$bin/open" setup) == ok ]]
if FINAL=disabled "$bin/open" setup >"$tmp/result"; then exit 1; fi
grep -qx disabled "$tmp/result"


# Use a private settings backend even when running under a real desktop session.
GSETTINGS_BACKEND=memory XDG_STATE_HOME="$HOME/state" python3 - "$bin/menu-font" <<'PY'
from gi.repository import Gio
import json
import runpy
import sys
from unittest.mock import patch

helper = runpy.run_path(sys.argv[1])
settings = Gio.Settings.new("org.gnome.desktop.interface")
settings.set_string("font-name", "Original 11")
shell = helper["config"] / "caelestia/shell.json"
shell.parent.mkdir(parents=True, exist_ok=True)
original = {"body": {"family": "Original", "large": {"size": 20}}, "mono": {"family": "Fixed"}, "clock": "Clock"}
shell.write_text(json.dumps({"appearance": {"font": original}}))
apply = helper["apply"]
with patch.dict(apply.__globals__, families=lambda: ["New Sans", "A & B"]):
    before = shell.read_bytes()
    apply("New Sans", settings)
    assert settings.get_string("font-name") == "New Sans 11"
    apply("A & B", settings)
    assert "A &amp; B" in helper["alias"].read_text()
    data = json.loads(shell.read_text())
    assert shell.read_bytes() == before
    assert helper["read_selection"]()["family"] == "A & B"
    assert data["appearance"]["font"]["mono"] == original["mono"]
    data["launcher"] = {"maxShown": 8}
    shell.write_text(json.dumps(data))
    apply(None, settings)
    assert settings.get_string("font-name") == "Original 11"
    assert json.loads(shell.read_text()) == {"appearance": {"font": original}, "launcher": {"maxShown": 8}}
    assert not helper["alias"].exists() and not helper["selection"].exists()
    settings.reset("font-name")
    apply("New Sans", settings)
    apply(None, settings)
    assert settings.get_user_value("font-name") is None
    try:
        apply("Unavailable", settings)
    except ValueError:
        pass
    else:
        raise AssertionError("accepted a missing font")
    # Upgrade from the original picker, either via Restore or another selection.
    for next_font in (None, "A & B"):
        data = {"appearance": {"font": original}, "launcher": {"maxShown": 8}}
        shell.write_text(json.dumps(data))
        chosen = json.loads(shell.read_text())
        font = chosen["appearance"]["font"]
        roles = ("body", "title", "label", "headline")
        old = {r: font.get(r, {}).get("family") for r in roles}
        old["clock"] = font["clock"]
        helper["legacy"].write_text(json.dumps({"shell": old, "gtk": "Former 12"}))
        for role in roles:
            font.setdefault(role, {})["family"] = "New Sans"
        font["clock"] = "New Sans"
        shell.write_text(json.dumps(chosen))
        settings.set_string("font-name", "New Sans 12")
        helper["alias"].write_text("unrelated rule")
        assert not helper["read_selection"]()
        try:
            apply(next_font, settings)
        except ValueError:
            pass
        else:
            raise AssertionError("accepted an unrelated rule")
        assert helper["alias"].read_text() == "unrelated rule"
        helper["alias"].write_text(helper["font_rule"]("New Sans"))
        assert helper["read_selection"]()["family"] == "New Sans"
        assert json.loads(shell.read_text()) == chosen
        apply(next_font, settings)
        assert not helper["legacy"].exists()
        assert json.loads(shell.read_text()) == data
        if next_font:
            assert helper["read_selection"]()["family"] == next_font
            apply(None, settings)
        assert settings.get_string("font-name") == "Former 12"
        assert not helper["alias"].exists()
PY

python3 - "$bin/menu-inhibitors" <<'PY'
from gi.repository import GLib
import runpy
import sys
from unittest.mock import Mock

inspect = runpy.run_path(sys.argv[1])["inspect"]
bus = Mock()
empty = GLib.Variant("(a(ssssuu))", ([],))
for capability in ("yes", "challenge", "no", "na"):
    bus.call_sync.side_effect = [GLib.Variant("(s)", (capability,)), empty]
    verb = "suspend-then-hibernate" if capability in ("yes", "challenge") else "suspend"
    assert inspect(bus, "suspend-then-hibernate") == {"action": verb, "items": []}
bus.call_sync.side_effect = [GLib.Variant("(a(ssssuu))", ([("sleep", "Player", "Playing", "block", 1000, 0)],))]
assert inspect(bus, "suspend")["items"][0]["who"] == "Player"
bus.call_sync.side_effect = GLib.Error("unavailable")
try:
    inspect(bus, "poweroff")
except GLib.Error:
    pass
else:
    raise AssertionError("a failed query was treated as an empty list")
PY
echo 'Launcher helper tests passed'
