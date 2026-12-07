#!/usr/bin/env bash
# Install the helper (mailbridge) of the mail, task and calendar widgets. No root needed.
# Gmail, Google Tasks and Google Calendar are read directly: put a widget on the desktop and enter your key there.
#   ~/.local/share/plasma/plasmoids/dev.yuya.mailwidget/contents/install-bridge.sh
#   ... install-bridge.sh --uninstall
# Earlier versions could also set up a background Thunderbird. Its service, launcher files and KWin rule are
# removed here when found; Thunderbird itself and its profiles are left as they are.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin/mailbridge"
UNITS="$HOME/.config/systemd/user"
ok() { printf '\033[1;32m✓\033[0m %s\n' "$*"; }

# ---- what earlier versions left for Thunderbird (only removed when it is there)
RULE=mailwidget-thunderbird-main
cleanup_thunderbird() {
  if [ -e "$UNITS/thunderbird-bg.service" ]; then
    systemctl --user disable --now thunderbird-bg.service 2>/dev/null || true
    rm -f "$UNITS/thunderbird-bg.service"
    ok "removed the widget's background Thunderbird (thunderbird-bg.service; Thunderbird and its profile are kept)"
  fi
  for f in "$HOME/.local/bin/mailwidget-open-app" "$HOME/.local/share/applications/thunderbird-widget.desktop"; do
    [ -e "$f" ] && rm -f "$f" && ok "removed $f"
  done
  command -v kreadconfig6 >/dev/null && command -v kwriteconfig6 >/dev/null || return 0
  local rules left
  rules=$(kreadconfig6 --file kwinrulesrc --group General --key rules)
  case ",$rules," in *",$RULE,"*) ;; *) return 0 ;; esac
  left=$(printf '%s' "$rules" | tr ',' '\n' | grep -vx "$RULE" | paste -sd, -) || true
  kwriteconfig6 --file kwinrulesrc --group General --key rules "$left"
  kwriteconfig6 --file kwinrulesrc --group General --key count "$(printf '%s' "$left" | tr ',' '\n' | grep -c . || true)"
  for k in Description wmclass wmclassmatch title titlematch skiptaskbar skiptaskbarrule skippager skippagerrule; do
    kwriteconfig6 --file kwinrulesrc --group "$RULE" --key "$k" --delete ""
  done
  qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || qdbus-qt6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
  ok "removed the KWin rule $RULE"
}

if [ "${1:-}" = "--uninstall" ]; then
  systemctl --user disable --now mailbridge.service 2>/dev/null || true
  cleanup_thunderbird
  rm -f "$BIN" "$HOME/.local/bin/mailbridge_ics.py" "$HOME/.local/bin/mailbridge_setup.py" "$HOME/.local/bin/mailbridge_store.py" "$HOME/.local/bin/mailbridge_google.py" \
    "$HOME/.local/bin/mailbridge-google" "$HOME/.local/bin/mailbridge-calendar" "$UNITS/mailbridge.service" \
    "$HOME/.local/share/knotifications6/mailbridge.notifyrc"
  systemctl --user daemon-reload
  ok "helper removed (the key in the wallet and ~/.config/mailbridge/ are left as they are)"
  exit 0
fi

for a in "$@"; do echo "unknown option: $a" >&2; exit 2; done

command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }
command -v secret-tool >/dev/null || { echo "secret-tool is required: the Google key is kept in the Secret Service only (Fedora, Arch: libsecret, Debian/Ubuntu: libsecret-tools)" >&2; exit 1; }
python3 -c 'import dateutil' 2>/dev/null || echo "note: without python3-dateutil iCal addresses cannot be read (Google Calendar, mail and tasks work)"

mkdir -p "$(dirname "$BIN")" "$UNITS"
cleanup_thunderbird
install -m 0755 "$HERE/bin/mailbridge" "$BIN"
install -m 0644 "$HERE/bin/mailbridge_ics.py" "$HOME/.local/bin/mailbridge_ics.py"
install -m 0755 "$HERE/bin/mailbridge-calendar" "$HOME/.local/bin/mailbridge-calendar"
install -m 0644 "$HERE/bin/mailbridge_google.py" "$HOME/.local/bin/mailbridge_google.py"
install -m 0755 "$HERE/bin/mailbridge-google" "$HOME/.local/bin/mailbridge-google"
install -m 0644 "$HERE/bin/mailbridge_setup.py" "$HOME/.local/bin/mailbridge_setup.py"
install -m 0644 "$HERE/bin/mailbridge_store.py" "$HOME/.local/bin/mailbridge_store.py"
install -m 0644 "$HERE/systemd/mailbridge.service" "$UNITS/mailbridge.service"
# 通知の登録（無いと「その他のアプリケーション」扱いで履歴に残らない）。2026-12-06 の版が置いた印の .desktop は片付ける
mkdir -p "$HOME/.local/share/knotifications6"
install -m 0644 "$HERE/mailbridge.notifyrc" "$HOME/.local/share/knotifications6/mailbridge.notifyrc"
rm -f "$HOME/.local/share/applications/mailbridge-mail.desktop" "$HOME/.local/share/applications/mailbridge-calendar.desktop"
systemctl --user daemon-reload
systemctl --user enable mailbridge.service && systemctl --user restart mailbridge.service
for _ in 1 2 3 4 5; do [ -s "$HOME/.config/mailbridge/token" ] && break; sleep 1; done
ok "helper running (mailbridge.service)"
echo "  Put the mail, task or calendar widget on the desktop: it shows how to connect to Google."
