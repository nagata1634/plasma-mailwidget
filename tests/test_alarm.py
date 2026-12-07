"""カレンダーのリマインダー（VALARM）の通知の試験。本物の Google・通知には触らない
（時計は作り物、通知の命令は記録だけ、HOME は一時フォルダ）。alarm_loop を外から何周か回し、
どの予定で通知の命令が出たか・記録（journal に出る行）に残ったかを見る。"""
import io, os, sys, tempfile, types, contextlib
T = tempfile.mkdtemp(); os.environ["HOME"] = T; sys.dont_write_bytecode = True
B = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../package/contents/bin"); sys.path.insert(0, B)
import importlib.util, importlib.machinery
l = importlib.machinery.SourceFileLoader("bridge", os.path.join(B, "mailbridge")); spec = importlib.util.spec_from_loader("bridge", l); m = importlib.util.module_from_spec(spec); l.exec_module(m)

FAILS = []
def check(name, cond, detail=""):
    print(("OK  " if cond else "NG  ") + name + ("" if cond else f"  ({detail})"))
    if not cond: FAILS.append(name)

T0 = 1_800_000_000.0   # 試験の「今」
def iso(t):
    from datetime import datetime, timezone
    return datetime.fromtimestamp(t, timezone.utc).isoformat()

def ev(i, cal, alarm_offsets, title=None):
    return {"id": i, "calendarId": cal, "title": title or ("予定" + i), "allDay": False,
            "start": iso(T0 + 3600), "location": "", "alarms": [iso(T0 + o) for o in alarm_offsets]}

def run(events, levels, rounds, refresh_at=None):
    """alarm_loop を rounds 周（1 周 20 秒）回す。refresh_at 周目に予定を読み直した体で同じ予定を入れ直す。
    通知の命令が出た予定の件名と、出力（記録）を返す"""
    clock = {"t": T0, "n": 0}
    def sleep(s):
        if clock["n"] >= rounds: raise SystemExit
        clock["n"] += 1; clock["t"] += s
        if refresh_at and clock["n"] == refresh_at:
            m.calendar["events"] = [dict(e) for e in events]   # 10 分ごとの読み直しで作り直された予定
    m.time = types.SimpleNamespace(time=lambda: clock["t"], sleep=sleep)
    m.calendar["events"] = events
    m.prefs["levels"] = levels
    shown = []
    m.subprocess.run = lambda argv, **k: (shown.append(argv[-2]), types.SimpleNamespace(stdout="", returncode=0, stderr=""))[1]
    m.threading.Thread = lambda target, args=(), daemon=None: types.SimpleNamespace(start=lambda: target(*args))
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        try: m.alarm_loop()
        except SystemExit: pass
    return shown, out.getvalue()

# 1. 30 秒後のリマインダー（「通知する」のカレンダー）→ 1 回だけ出る
shown, log = run([ev("a", "cal1", [30])], {"cal1": "notify"}, rounds=6)
check("時刻が来たら通知する", shown == ["予定a"], shown)
check("通知したことが記録に残る", "calendar: notify" in log and "予定a" in log, log)

# 2. 「表示のみ」のカレンダーは出さない
shown, log = run([ev("b", "cal2", [30])], {"cal2": "show"}, rounds=6)
check("表示のみは通知しない", shown == [], shown)

# 3. 起動前（過去）のリマインダーは出さない
shown, log = run([ev("c", "cal1", [-60])], {"cal1": "notify"}, rounds=6)
check("起動前の分は出さない", shown == [], shown)

# 4. 読み直しで予定が作り直されても、同じリマインダーを二度出さない
shown, log = run([ev("d", "cal1", [30])], {"cal1": "notify"}, rounds=8, refresh_at=4)
check("読み直しても二度出さない", shown == ["予定d"], shown)

# 5. 通知の命令が失敗したら、カレンダーの失敗として記録する（メールと取り違えない）
m_fail = []
shown, log = run([ev("e", "cal1", [30])], {"cal1": "notify"}, rounds=0)   # 準備だけ
def boom(argv, **k): raise OSError("no notify-send")
clock_events = [ev("e", "cal1", [30])]
m.subprocess.run = boom
m.calendar["events"] = clock_events
out = io.StringIO()
with contextlib.redirect_stdout(out):
    m.notify(clock_events[0])
check("失敗はカレンダーの失敗として記録", "notify calendar" in out.getvalue(), out.getvalue())

# 6. 通知が KDE の通知の登録（notifyrc）の種類を名乗る。名乗らないと「その他のアプリケーション」扱いで履歴（ベル）に残らない
argvs = []
m.subprocess.run = lambda argv, **k: (argvs.append(argv), types.SimpleNamespace(stdout="", returncode=0, stderr=""))[1]
with contextlib.redirect_stdout(io.StringIO()):
    m.notify(ev("f", "cal1", [30]))
check("カレンダーの通知が種類（予定の通知）を名乗る", "string:x-kde-appname:mailbridge" in " ".join(argvs[0]) and "string:x-kde-eventId:calendar" in " ".join(argvs[0]), argvs)
m.subprocess.run = lambda argv, **k: (argvs.append(argv), types.SimpleNamespace(stdout="", returncode=0, stderr=""))[1]
m.notify_mail({"from": "差出人", "subject": "件名"})
check("メールの通知が種類（新着メール）を名乗る", "string:x-kde-eventId:mail" in " ".join(argvs[-1]), argvs[-1])
import configparser
rc = configparser.ConfigParser(interpolation=None); rc.optionxform = str
rc.read(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../package/contents/mailbridge.notifyrc"), encoding="utf-8")
check("notifyrc に名乗る種類がそろっている", {"Global", "Event/mail", "Event/calendar"} <= set(rc.sections()), rc.sections())

print("\n失敗:", FAILS if FAILS else "なし")
sys.exit(1 if FAILS else 0)
