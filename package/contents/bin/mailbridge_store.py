"""ICS の予定の登録。名前と番号は ~/.config/mailbridge/calendars.json、秘密のアドレスは Secret Service（KWallet など）にだけ置く。
前の版のファイルにアドレスが残っていれば、保存して読み返せたときだけファイルから消す。"""
import json
import os

import mailbridge_google as g

CONF = os.path.expanduser("~/.config/mailbridge/calendars.json")
LABEL = "Calendar widget: secret calendar addresses"
_urls: dict[str, str] = {}  # 一度読めたら、保管庫が閉じても続けて使う


class Closed(Exception):
    """アドレスを読めない（保管庫が閉じている）"""


def _read_file() -> list:
    try:
        with open(CONF) as f:
            data = json.load(f)
        return data if isinstance(data, list) else []
    except (OSError, ValueError):
        return []


def _write_file(cals: list) -> None:
    os.makedirs(os.path.dirname(CONF), mode=0o700, exist_ok=True)
    fd = os.open(CONF + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(cals, f, ensure_ascii=False, indent=2)
    os.replace(CONF + ".tmp", CONF)


def names() -> list:
    """アドレスなしの一覧（保管庫に触らない）"""
    return [{k: v for k, v in c.items() if k != "url"} for c in _read_file()]


def load() -> list:
    """アドレス付きの一覧。読めないものは url が空"""
    cals = _read_file()
    missing = [c for c in cals if not c.get("url") and c["id"] not in _urls]
    if missing:
        try:
            _urls.update(json.loads(g.load("ics", "urls")))
        except (g.GoogleError, ValueError):
            pass
    return [{**c, "url": c.get("url") or _urls.get(c["id"], "")} for c in cals]


def save(cals: list) -> None:
    """全部のアドレスを保管庫へ。書いて読み返せなければ、何も変えない"""
    if any(not c.get("url") for c in cals):
        raise Closed
    want = {c["id"]: c["url"] for c in cals}
    try:
        g.save("ics", "urls", LABEL, json.dumps(want))
        ok = json.loads(g.load("ics", "urls")) == want
    except Exception:
        ok = False
    if not ok:
        raise Closed
    _urls.clear()
    _urls.update(want)
    _write_file([{k: v for k, v in c.items() if k != "url"} for c in cals])


def migrate() -> bool:
    """前の版のファイルに残ったアドレスを保管庫へ移す。移したら True"""
    if not any(c.get("url") for c in _read_file()):
        return False
    try:
        save(load())
        return True
    except Closed:
        return False
