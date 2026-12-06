"""新着メールの通知の試験。本物の Gmail・通知・保管庫には触らない（Gmail は作り物、通知の命令は記録だけ、HOME は一時フォルダ）。
mail_loop を外から何周か回し、どのメールで通知の命令が出たかを見る。"""
import os, sys, tempfile, types
T = tempfile.mkdtemp(); os.environ["HOME"] = T; sys.dont_write_bytecode = True
B = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../package/contents/bin"); sys.path.insert(0, B)
import importlib.util, importlib.machinery
l = importlib.machinery.SourceFileLoader("bridge", os.path.join(B, "mailbridge")); spec = importlib.util.spec_from_loader("bridge", l); m = importlib.util.module_from_spec(spec); l.exec_module(m)

KEEP = m.Mail.KEEP
def msg(i, hhmm, read=False):
    return {"id": i, "from": "差出人" + i, "subject": "件名" + i, "date": f"2026-12-06T{hhmm}:00.000Z", "read": read}

def run(rounds):
    """rounds: 周ごとの受信トレイ（新しい順でなくてよい）。通知の命令が出たメールの id を周ごとに返す"""
    shown, i = [], {"n": 0}
    def collect(label="INBOX", unread_only=False):
        ms = sorted(rounds[i["n"]], key=lambda x: x["date"], reverse=True)
        return {"unread": sum(not x["read"] for x in ms), "account": "x", "messages": ms}
    m.mail.collect, m.mail.labels, m.mail.forget_except = collect, (lambda: []), (lambda keep: None)
    m.save_json, m.refresh_avatar = (lambda *a, **k: None), (lambda: None)
    per = [[] for _ in rounds]
    m.subprocess.run = lambda argv, **k: (per[i["n"]].append(argv[-2].removeprefix("差出人")), types.SimpleNamespace(stdout="", returncode=0, stderr=""))[1]
    m.threading.Thread = lambda target, args=(), daemon=None: types.SimpleNamespace(start=lambda: target(*args))   # 通知は順に（待たない）
    class Wake:
        def wait(self, t):
            if i["n"] + 1 >= len(rounds): raise SystemExit
            i["n"] += 1
        def clear(self): pass
        def set(self): pass
    m.mail_wake = Wake()
    try: m.mail_loop()
    except SystemExit: pass
    return per

old = [msg(f"o{k}", f"{k // 60:02d}:{k % 60:02d}") for k in range(5)]
# 1. 最初の一周は知らせない（起動しただけ）。2 周目に来た未読だけ知らせる。既読で来たものは知らせない
assert run([old, old + [msg("n1", "06:00")], old + [msg("n1", "06:00"), msg("n2", "06:05", read=True)]]) == [[], ["n1"], []]
# 2. 届いた順と日付が前後する: 14:27 の既読を見た後に、日付 14:20 の未読が届いた → 知らせる（2026-12-06 黙って捨てられていた）
a = old + [msg("r", "05:27", read=True)]
assert run([old, a, a + [msg("late", "05:20")]]) == [[], [], ["late"]], "日付が前後した新着が捨てられた"
# 3. 枠（KEEP 件）がいっぱいで、1 通アーカイブして下から古い未読が繰り上がってきた → 知らせない
full = [msg(f"f{k:02d}", f"10:{k:02d}") for k in range(KEEP)]
below = msg("below", "09:00")
assert run([full, full[1:] + [below]]) == [[], []], "繰り上がってきた古いメールを知らせた"
# 4. 一度に 6 通以上届いても、知らせるのは 5 通まで
many = [msg(f"m{k}", f"07:{k:02d}") for k in range(7)]
assert len(run([old, old + many])[1]) == 5
print("ok test_notify")
