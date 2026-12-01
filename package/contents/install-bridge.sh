#!/usr/bin/env bash
# Install the helper (mailbridge) of the mail, task and calendar widgets. No root needed.
# Gmail and Google Tasks are read directly: put the widget on the desktop and enter your key there.
#   install-bridge.sh                 the helper only
#   install-bridge.sh --thunderbird   also a background Thunderbird (for other mail accounts, or as a fallback)
# A Thunderbird set up earlier is left running as it is.
# The widget's Thunderbird is separate from the one you open from the launcher: its own profile
# (sign in to your mail account once there) and its own app id "thunderbird-widget".
#   ~/.local/share/plasma/plasmoids/dev.yuya.mailwidget/contents/install-bridge.sh --thunderbird [--kwin-rule]
#     --kwin-rule  keep the widget Thunderbird's main window out of the taskbar and pager (KWin rule)
#   ... install-bridge.sh --uninstall
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin/mailbridge"
UNITS="$HOME/.config/systemd/user"
RULE=mailwidget-thunderbird-main
ok() { printf '\033[1;32m✓\033[0m %s\n' "$*"; }

if [ "${1:-}" = "--uninstall" ]; then
  systemctl --user disable --now thunderbird-bg.service mailbridge.service 2>/dev/null || true
  rm -f "$BIN" "$HOME/.local/bin/mailbridge_ics.py" "$HOME/.local/bin/mailbridge_setup.py" "$HOME/.local/bin/mailbridge_store.py" "$HOME/.local/bin/mailbridge_google.py" "$HOME/.local/bin/mailbridge-google" "$HOME/.local/bin/mailbridge-calendar" "$HOME/.local/bin/mailwidget-open-app" "$UNITS/mailbridge.service" "$UNITS/thunderbird-bg.service" \
    "$HOME/.local/share/applications/thunderbird-widget.desktop"
  systemctl --user daemon-reload
  ok "helper removed (the widget profile, the key in ~/.config/mailbridge/ and the KWin rule are left as they are)"
  exit 0
fi

THUNDERBIRD=""
for a in "$@"; do
  case "$a" in
    --thunderbird | --kwin-rule) THUNDERBIRD=1 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }
command -v secret-tool >/dev/null || { echo "secret-tool is required: the Google key is kept in the Secret Service only (Fedora, Arch: libsecret, Debian/Ubuntu: libsecret-tools)" >&2; exit 1; }
python3 -c 'import dateutil' 2>/dev/null || echo "note: without python3-dateutil the Calendar Widget stays empty (mail and tasks work)"
if [ -n "$THUNDERBIRD" ]; then
# Thunderbird: Flatpak (ESR / regular) or a native install
tb=""
for id in org.mozilla.thunderbird_esr org.mozilla.Thunderbird net.thunderbird.Thunderbird; do
  if flatpak info "$id" >/dev/null 2>&1; then tb="/usr/bin/flatpak run $id"; app="$id"; break; fi
done
if [ -z "$tb" ] && command -v thunderbird >/dev/null; then tb="$(command -v thunderbird)"; app=thunderbird; fi
[ -n "$tb" ] || { echo "Thunderbird was not found (Flathub: org.mozilla.thunderbird_esr)" >&2; exit 1; }
case "$app" in thunderbird) profile="$HOME/.thunderbird/mailwidget";; *) profile="$HOME/.var/app/$app/.thunderbird/mailwidget";; esac
fi

mkdir -p "$(dirname "$BIN")" "$UNITS"
install -m 0755 "$HERE/bin/mailbridge" "$BIN"
install -m 0644 "$HERE/bin/mailbridge_ics.py" "$HOME/.local/bin/mailbridge_ics.py"
install -m 0755 "$HERE/bin/mailbridge-calendar" "$HOME/.local/bin/mailbridge-calendar"
install -m 0644 "$HERE/bin/mailbridge_google.py" "$HOME/.local/bin/mailbridge_google.py"
install -m 0755 "$HERE/bin/mailbridge-google" "$HOME/.local/bin/mailbridge-google"
install -m 0644 "$HERE/bin/mailbridge_setup.py" "$HOME/.local/bin/mailbridge_setup.py"
install -m 0644 "$HERE/bin/mailbridge_store.py" "$HOME/.local/bin/mailbridge_store.py"
install -m 0644 "$HERE/systemd/mailbridge.service" "$UNITS/mailbridge.service"
systemctl --user daemon-reload
systemctl --user enable mailbridge.service && systemctl --user restart mailbridge.service
for _ in 1 2 3 4 5; do [ -s "$HOME/.config/mailbridge/token" ] && break; sleep 1; done
ok "helper running (mailbridge.service)"
if [ -z "$THUNDERBIRD" ]; then
  echo "  Put the mail or task widget on the desktop: it shows how to connect to Google."
  exit 0
fi

# ---- Thunderbird (only with --thunderbird) ----
mkdir -p "$profile/extensions" "$HOME/.local/share/applications"
printf '#!/bin/sh\n# the normal Thunderbird (the widget avatar opens it)\nexec %s "$@"\n' "$tb" > "$HOME/.local/bin/mailwidget-open-app"
chmod 0755 "$HOME/.local/bin/mailwidget-open-app"
sed -e "s|@THUNDERBIRD@|$tb|" -e "s|@PROFILE@|$profile|" "$HERE/systemd/thunderbird-bg.service" > "$UNITS/thunderbird-bg.service"
# widget profile: the add-on is enabled without asking, no own popups (the add-on notifies), headers only (no offline copy of mail)
cat > "$profile/user.js" <<'PREFS'
user_pref("extensions.autoDisableScopes", 0);
// look at the profile's extensions folder on every start, so a newer mailwidget.xpi is picked up
user_pref("extensions.startupScanScopes", 5);
user_pref("mail.biff.show_alert", false);
user_pref("mail.shell.checkDefaultClient", false);
user_pref("mail.server.default.offline_download", false);
// tasks (Task Widget): Thunderbird has no standard add-on API for tasks yet, so the add-on bundles Thunderbird's draft
// calendar API; Thunderbird runs such "experiments" only for listed add-ons (ours, and Provider for Google Calendar)
user_pref("extensions.experiments.allowed", "tbpro-add-on@thunderbird.net,owl@beonex.com,mailwidget@nagata1634.github.io,{a62ef8ec-5fdc-40c2-873c-223b8a6925cc}");
// task reminders: not Thunderbird's own window
user_pref("calendar.alarms.show", false);
user_pref("calendar.alarms.playsound", false);
// Provider for Google Calendar skips its sync when nobody has touched Thunderbird for 5 minutes; this one is never touched (0 = never skip)
user_pref("calendar.google.idleTime", 0);
PREFS
# a newer mailwidget.xpi is only noticed when the add-on database is rebuilt (the key in the add-on's storage is kept)
rm -f "$profile/addonStartup.json.lz4" "$profile/extensions.json"
[ -f "$HERE/mailwidget.xpi" ] && install -m 0644 "$HERE/mailwidget.xpi" "$profile/extensions/mailwidget@nagata1634.github.io.xpi"
# icon and name for the widget's Thunderbird windows in the task manager
cat > "$HOME/.local/share/applications/thunderbird-widget.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Thunderbird (Mail Widget)
Exec=$tb --name thunderbird-widget --class thunderbird-widget --profile $profile
Icon=$app
StartupWMClass=thunderbird-widget
NoDisplay=true
DESKTOP
systemctl --user daemon-reload
systemctl --user enable --now thunderbird-bg.service
ok "the widget's Thunderbird started (thunderbird-bg.service, profile $profile)"
echo "  Sign in to your mail account once in the Thunderbird window that opened (it is the widget's own profile)."

for a in "$@"; do
  case "$a" in
    --kwin-rule)
      n=$(kreadconfig6 --file kwinrulesrc --group General --key rules)
      case ",$n," in *",$RULE,"*) ;; *) kwriteconfig6 --file kwinrulesrc --group General --key rules "${n:+$n,}$RULE" ;; esac
      kwriteconfig6 --file kwinrulesrc --group General --key count "$(( $(kreadconfig6 --file kwinrulesrc --group General --key rules | tr ',' '\n' | grep -c .) ))"
      g=(--file kwinrulesrc --group "$RULE")
      kwriteconfig6 "${g[@]}" --key Description "Mail Widget: keep the widget Thunderbird's main window out of the taskbar"
      kwriteconfig6 "${g[@]}" --key wmclass thunderbird-widget; kwriteconfig6 "${g[@]}" --key wmclassmatch 1
      # the main window's title ends with "<account> - Mozilla Thunderbird"; message windows show "<subject> - ..."
      kwriteconfig6 "${g[@]}" --key title '@[^ ]+ - Mozilla Thunderbird$'; kwriteconfig6 "${g[@]}" --key titlematch 3
      kwriteconfig6 "${g[@]}" --key skiptaskbar true; kwriteconfig6 "${g[@]}" --key skiptaskbarrule 2
      kwriteconfig6 "${g[@]}" --key skippager true; kwriteconfig6 "${g[@]}" --key skippagerrule 2
      qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || qdbus-qt6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
      ok "KWin rule added ($RULE)";;
  esac
done

if command -v wl-copy >/dev/null; then
  wl-copy < "$HOME/.config/mailbridge/token" >/dev/null 2>&1
  ok "the key is on your clipboard: Thunderbird > Add-ons > Mail Widget bridge > Preferences > paste > Save"
else
  echo "Paste the content of ~/.config/mailbridge/token in Thunderbird > Add-ons > Mail Widget bridge > Preferences"
fi
