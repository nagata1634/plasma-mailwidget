"""ウィジェットごとの「新着の通知」の試験（2026-12-07）。本物の Gmail・通知には触らない
（Gmail は作り物、通知の命令は記録だけ、HOME は一時フォルダ）。
ウィジェットが GET /state?…&notify=1|0 で伝えた体で want_notify を呼び、mail_loop を 2 周回して、
どのメールで通知の命令が出たかを見る。"""
import os, sys, tempfile, time, types
T = tempfile.mkdtemp(); os.environ["HOME"] = T; sys.dont_write_bytecode = True
B = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../package/contents/bin"); sys.path.insert(0, B)
import importlib.util, importlib.machinery
l = importlib.machinery.SourceFileLoader("bridge", os.path.join(B, "mailbridge")); spec = importlib.util.spec_from_loader("bridge", l); m = importlib.util.module_from_spec(spec); l.exec_module(m)

FAILS = []
def check(name, cond, detail=""):
    print(("OK  " if cond else "NG  ") + name + ("" if cond else f"  ({detail})"))
    if not cond: FAILS.append(name)

def msg(i, hhmm="06:00", read=False):
    return {"id": i, "from": "差出人" + i, "subject": "件名" + i, "date": f"2026-12-07T{hhmm}:00.000Z", "read": read}

base = [msg(f"o{k}", f"05:{k:02d}") for k in range(3)]
SPAM, IMP = "Label_88|0", "IMPORTANT|1"

def run(second, widgets, views=(SPAM, IMP)):
    """second: 2 周目の見え方ごとの新着（1 周目は base だけ）。widgets: [(見え方, 通知する?)]。
    通知の命令が出たメールの id を返す"""
    m.notify_wants.clear(); m.notified.clear(); m.views.clear(); m.notify_said = 0.0
    for key in views:
        label, unread = key.split("|")
        m.views[key] = {"label": label, "unread": unread == "1", "asked": time.time(), "state": None}
    for key, on in widgets:
        m.want_notify(key, on)
    n = {"i": 0}
    def collect(label="INBOX", unread_only=False):
        key = f"{label}|{int(unread_only)}"
        ms = base + (second.get(key, []) if n["i"] else [])
        return {"unread": sum(not x["read"] for x in ms), "account": "x", "messages": ms}
    m.mail.collect, m.mail.labels, m.mail.forget_except = collect, (lambda: []), (lambda keep: None)
    m.save_json, m.refresh_avatar = (lambda *a, **k: None), (lambda: None)
    shown = []
    m.subprocess.run = lambda argv, **k: (shown.append(argv[-2].removeprefix("差出人")), types.SimpleNamespace(stdout="", returncode=0, stderr=""))[1]
    m.threading.Thread = lambda target, args=(), daemon=None: types.SimpleNamespace(start=lambda: target(*args))
    class Wake:
        def wait(self, t):
            if n["i"] >= 1: raise SystemExit
            n["i"] += 1
        def clear(self): pass
        def set(self): pass
    m.mail_wake = Wake()
    try: m.mail_loop()
    except SystemExit: pass
    return shown

# 1. 前のウィジェット（notify= を言わない）だけ: 前と同じく受信トレイ全体の新着だけ知らせる
got = run({"INBOX|0": [msg("in1")], SPAM: [msg("sp1")]}, [])
check("前のウィジェットだけ: 受信トレイの新着だけ", got == ["in1"], got)

# 2. 全メール=通知する、迷惑=通知しない: 迷惑の新着は知らせない
got = run({"INBOX|0": [msg("in2")], SPAM: [msg("sp2")]}, [("INBOX|0", True), (SPAM, False)])
check("迷惑=しない: 迷惑の新着は知らせない", got == ["in2"], got)

# 3. 迷惑=通知する にすれば知らせる
got = run({SPAM: [msg("sp3")]}, [("INBOX|0", True), (SPAM, True)])
check("迷惑=する: 迷惑の新着も知らせる", got == ["sp3"], got)

# 4. 全メールと重要の未読の両方で新着になった同じメールは 1 回だけ
got = run({"INBOX|0": [msg("both")], IMP: [msg("both")]}, [("INBOX|0", True), (IMP, True)])
check("同じメールは 1 回だけ", got == ["both"], got)

# 5. 全部「通知しない」なら何も知らせない（受信トレイ全体に戻らない）
got = run({"INBOX|0": [msg("in5")], SPAM: [msg("sp5")]}, [("INBOX|0", False), (SPAM, False)])
check("全部しない: 知らせない", got == [], got)

# 6. 「しない」に切り替えたら止まる（前に「する」と言われてから 30 秒以上たっていれば、すぐ）
m.notify_wants.clear(); m.notify_said = 0.0
m.notify_wants["INBOX|0"] = time.time() - 60
m.want_notify("INBOX|0", False)
check("しないに切り替えたら止まる", "INBOX|0" not in m.notify_keys(), m.notify_keys())
# 同じ見え方を 2 つのウィジェットで見ていて片方が「する」なら、もう片方の「しない」で止めない
m.want_notify("INBOX|0", True); m.want_notify("INBOX|0", False)
check("同じ見え方の片方が「する」なら止めない", "INBOX|0" in m.notify_keys(), m.notify_keys())

print("\n失敗:", FAILS if FAILS else "なし")
sys.exit(1 if FAILS else 0)
