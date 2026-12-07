#!/usr/bin/env bash
# 入れ方の試験。HOME は一時フォルダ、systemctl などは作り物（本物の設定には触らない）
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; export HOME="$T/h"; mkdir -p "$HOME" "$T/bin"
for c in systemctl flatpak secret-tool wl-copy kwriteconfig6 qdbus6; do printf '#!/bin/bash\necho "%s $*" >> %s/log\n' $c "$T" > "$T/bin/$c"; chmod +x "$T/bin/$c"; done
# kreadconfig6 は $T/rules の中身を返す（KWin の規則の一覧）
printf '#!/bin/bash\necho "kreadconfig6 $*" >> %s/log\ncat %s/rules 2>/dev/null || true\n' "$T" "$T" > "$T/bin/kreadconfig6"; chmod +x "$T/bin/kreadconfig6"
export PATH="$T/bin:$PATH"; mkdir -p "$HOME/.config/mailbridge"; echo t > "$HOME/.config/mailbridge/token"
I="$here/package/contents/install-bridge.sh"; U="$HOME/.config/systemd/user"
mkdir -p "$HOME/.local/share/applications"; echo x > "$HOME/.local/share/applications/mailbridge-mail.desktop"; bash "$I" >/dev/null; ls "$HOME/.local/bin" | grep -qx mailbridge_setup.py; [ -s "$HOME/.local/share/knotifications6/mailbridge.notifyrc" ]; [ ! -e "$HOME/.local/share/applications/mailbridge-mail.desktop" ]; [ -s "$U/mailbridge.service" ]; [ ! -e "$U/thunderbird-bg.service" ]; [ ! -e "$HOME/.local/bin/mailwidget-open-app" ]
! grep -qE 'thunderbird|flatpak|wl-copy|kwriteconfig6' "$T/log"; grep -q 'restart mailbridge.service' "$T/log"; echo "合格 中継だけ"
! bash "$I" --thunderbird >/dev/null 2>&1; ! bash "$I" --kwin-rule >/dev/null 2>&1; [ ! -e "$U/thunderbird-bg.service" ]; echo "合格 Thunderbird を入れる指定は無い"
! bash "$I" --nazo >/dev/null 2>&1; echo "合格 知らない指定は断る"

# 前の版が残したもの: 片付ける。Thunderbird のプロファイルは消さない
: > "$T/log"; echo "[Unit]" > "$U/thunderbird-bg.service"; echo x > "$HOME/.local/bin/mailwidget-open-app"
mkdir -p "$HOME/.local/share/applications" "$HOME/.var/app/org.mozilla.thunderbird_esr/.thunderbird/mailwidget"; echo x > "$HOME/.local/share/applications/thunderbird-widget.desktop"
echo keep > "$HOME/.var/app/org.mozilla.thunderbird_esr/.thunderbird/mailwidget/prefs.js"
echo "abc,mailwidget-thunderbird-main,xyz" > "$T/rules"
bash "$I" >/dev/null
[ ! -e "$U/thunderbird-bg.service" ] && [ ! -e "$HOME/.local/bin/mailwidget-open-app" ] && [ ! -e "$HOME/.local/share/applications/thunderbird-widget.desktop" ]
grep -q 'systemctl --user disable --now thunderbird-bg.service' "$T/log"
grep -q 'kwriteconfig6 --file kwinrulesrc --group General --key rules abc,xyz' "$T/log"; grep -q 'kwriteconfig6 --file kwinrulesrc --group General --key count 2' "$T/log"
grep -q 'kwriteconfig6 --file kwinrulesrc --group mailwidget-thunderbird-main --key wmclass --delete' "$T/log"; grep -q 'qdbus6 org.kde.KWin /KWin reconfigure' "$T/log"
! grep -qE 'kwriteconfig6 .*--group (abc|xyz)' "$T/log"
[ "$(cat "$HOME/.var/app/org.mozilla.thunderbird_esr/.thunderbird/mailwidget/prefs.js")" = keep ]; [ -s "$U/mailbridge.service" ]; echo "合格 前の Thunderbird の片付け"
: > "$T/log"; echo "mailwidget-thunderbird-main" > "$T/rules"; bash "$I" >/dev/null
grep -q 'key rules $' "$T/log" && grep -q 'key count 0' "$T/log"; echo "合格 規則が 1 つだけでも片付ける"
: > "$T/log"; echo "abc" > "$T/rules"; bash "$I" >/dev/null; ! grep -q kwriteconfig6 "$T/log"; ! grep -q thunderbird "$T/log"; echo "合格 片付けた後の入れ直しでは何もしない"

rm "$T/bin/secret-tool"; if ! command -v secret-tool >/dev/null; then ! bash "$I" >/dev/null 2>&1; echo "合格 secret-tool が無ければ断る"; fi
echo x > "$HOME/.local/bin/mailwidget-open-app"; echo "[Unit]" > "$U/thunderbird-bg.service"
bash "$I" --uninstall >/dev/null 2>&1; [ -z "$(ls "$HOME/.local/bin")" ]; [ ! -e "$U/thunderbird-bg.service" ]; [ ! -e "$U/mailbridge.service" ]; [ ! -e "$HOME/.local/share/knotifications6/mailbridge.notifyrc" ]; [ -e "$HOME/.var/app/org.mozilla.thunderbird_esr/.thunderbird/mailwidget/prefs.js" ]; echo "合格 外す"
