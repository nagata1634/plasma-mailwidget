#!/usr/bin/env bash
# 入れ方の試験。HOME は一時フォルダ、systemctl などは作り物（本物の設定には触らない）
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; export HOME="$T/h"; mkdir -p "$HOME" "$T/bin"
for c in systemctl flatpak secret-tool wl-copy kreadconfig6 kwriteconfig6 qdbus6; do printf '#!/bin/bash\necho "%s $*" >> %s/log\n' $c "$T" > "$T/bin/$c"; chmod +x "$T/bin/$c"; done
export PATH="$T/bin:$PATH"; mkdir -p "$HOME/.config/mailbridge"; echo t > "$HOME/.config/mailbridge/token"
I="$here/package/contents/install-bridge.sh"
bash "$I" >/dev/null; ls "$HOME/.local/bin" | grep -qx mailbridge_setup.py; [ ! -e "$HOME/.config/systemd/user/thunderbird-bg.service" ]; [ ! -e "$HOME/.local/bin/mailwidget-open-app" ]
! grep -qE 'thunderbird|flatpak|wl-copy' "$T/log"; echo "合格 中継だけ"
: > "$T/log"; bash "$I" --thunderbird >/dev/null; [ -s "$HOME/.config/systemd/user/thunderbird-bg.service" ]; grep -q 'enable --now thunderbird-bg' "$T/log"; echo "合格 Thunderbird 付き"
: > "$T/log"; bash "$I" >/dev/null; [ -s "$HOME/.config/systemd/user/thunderbird-bg.service" ]; ! grep -q 'disable' "$T/log"; echo "合格 入れ直しても前の Thunderbird は止めない"
! bash "$I" --nazo >/dev/null 2>&1; echo "合格 知らない指定は断る"
rm "$T/bin/secret-tool"; if ! command -v secret-tool >/dev/null; then ! bash "$I" >/dev/null 2>&1; echo "合格 secret-tool が無ければ断る"; fi
bash "$I" --uninstall >/dev/null 2>&1; [ -z "$(ls "$HOME/.local/bin")" ]; echo "合格 外す"
