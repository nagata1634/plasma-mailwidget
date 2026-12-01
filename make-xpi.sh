#!/bin/bash
# thunderbird-addon/ → package/contents/mailwidget.xpi（ウィジェットのパッケージに同梱し、install-bridge.sh がウィジェット用のプロファイルへ入れる）
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/thunderbird-addon"
python3 - <<'PY'
import os, zipfile
out = "../package/contents/mailwidget.xpi"
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for d, _, fs in sorted(os.walk(".")):
        for f in sorted(fs):
            z.write(os.path.join(d, f)[2:])
print(out)
PY
