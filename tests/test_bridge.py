"""中継の口の試験。本物の Google・KWallet・ブラウザには触らない。保管庫と通信は作り物、HOME は一時フォルダ。"""
import base64, json, os, sys, tempfile, threading, urllib.error, urllib.parse, urllib.request
T = tempfile.mkdtemp(); os.environ["HOME"] = T; sys.dont_write_bytecode = True
B = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../package/contents/bin"); sys.path.insert(0, B)
import importlib.util, importlib.machinery
import mailbridge_google as g
vault = {("google-mail", "client"): json.dumps({"installed": {"client_id": "i", "client_secret": "s"}}), ("google-mail", "refresh"): "r"}
def load(s, k):
    if (s, k) not in vault: raise g.GoogleError(f"no {s} {k} in the secret store")
    return vault[(s, k)]
g.load = load
granted, calls = [g.SCOPES["google-mail"]], []
def send(req):
    calls.append((req.get_method(), req.full_url, dict(req.header_items())))
    if req.full_url == g.TOKEN_URL: return {"access_token": "AT", "expires_in": 3600, "scope": granted[0]}
    if req.full_url == g.USERINFO_URL: return {"sub": "1", "name": "N", "picture": picture[0]}
    raise g.GoogleError("HTTP 404")
g.send = send
l = importlib.machinery.SourceFileLoader("bridge", os.path.join(B, "mailbridge")); spec = importlib.util.spec_from_loader("bridge", l); m = importlib.util.module_from_spec(spec); l.exec_module(m)
opened = []
m.open_gmail = opened.append                                                                   # ブラウザは開かない
srv = m.ThreadingHTTPServer(("127.0.0.1", 0), m.Handler); threading.Thread(target=srv.serve_forever, daemon=True).start()
def call(path, body=None, token=None, method=None):
    r = urllib.request.Request(f"http://127.0.0.1:{srv.server_port}{path}", None if body is None else json.dumps(body).encode(), headers={"X-Mailbridge-Token": m.TOKEN if token is None else token}, method=method)
    try:
        with urllib.request.urlopen(r, timeout=5) as x: return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"{}")

# ---- Gmail の画面の場所
F = m.gmail_fragment
assert [F("INBOX"), F("IMPORTANT"), F("STARRED")] == ["#inbox", "#imp", "#starred"]
assert F("Label_1", name="仕事/大事 な") == "#label/" + urllib.parse.quote_plus("仕事/大事 な") and "/" not in F("Label_1", name="a/b")[len("#label/"):]
assert F("Label_9") == "#inbox"                                                                # 名前が分からなければ受信トレイ
assert F("INBOX", True) == "#search/is%3Aunread+in%3Ainbox" and F("IMPORTANT", True) == "#search/is%3Aunread+is%3Aimportant" and F("STARRED", True) == "#search/is%3Aunread+is%3Astarred"
assert urllib.parse.unquote_plus(F("Label_1", True, "仕事/大事 な")) == "#search/is:unread label:仕事-大事-な"
print("合格 開く場所")

# ---- メールはいつもブラウザの Gmail で開く（直結が動いていなくても）
assert not m.mail_active()
assert call("/command", {"type": "open", "id": "18c0ffee12345678"}) == (200, {}) and opened[-1] == "#all/18c0ffee12345678"
assert call("/command", {"type": "open", "id": "../x"})[0] == 400 and call("/command", {"type": "open", "id": 12345678})[0] == 400
assert call("/command", {"type": "compose"})[0] == 200 and opened[-1] == "#inbox?compose=new"
assert call("/command", {"type": "inbox"})[0] == 200 and opened[-1] == "#inbox"
assert call("/command", {"type": "inbox", "label": "STARRED", "unread": True})[0] == 200 and opened[-1] == "#search/is%3Aunread+is%3Astarred"
assert call("/command", {"type": "inbox", "label": "Label_7", "labelName": "旅行"})[0] == 200 and opened[-1] == "#label/" + urllib.parse.quote_plus("旅行")
m.labels = [{"id": "Label_7", "name": "旅 行"}]
assert call("/command", {"type": "inbox", "label": "Label_7", "labelName": "古い名前"})[0] == 200 and opened[-1] == "#label/%E6%97%85+%E8%A1%8C"   # Gmail から読んだ名前を使う
assert call("/command", {"type": "inbox", "label": "a b"})[0] == 400 and call("/command", {"type": "inbox", "label": "x" * 65})[0] == 400
n = len(opened); assert call("/command", {"type": "nazo"})[0] == 400 and call("/command", {"type": "open"}, token="x")[0] == 401 and len(opened) == n
print("合格 ブラウザの Gmail で開く")

# ---- Thunderbird のアドオン向けの口は無い
assert call("/state", {"unread": 3, "messages": []})[0] == 404 and call("/tasks", {"lists": [], "tasks": []})[0] == 404 and call("/commands")[0] == 404
assert call("/state")[1]["unread"] == 0 and call("/state")[1]["alive"] is False                # 置かれていない
assert call("/command", {"type": "task-add", "listId": "unknown", "title": "x"})[0] == 400 and not m.google_commands   # Google のリストでなければ断る
m.tasks = {"lists": [{"id": "L1", "name": "リスト"}], "tasks": [], "updated": None}
assert call("/command", {"type": "task-complete", "listId": "L1", "id": "t1"})[0] == 200 and m.google_commands[-1]["id"] == "t1" and m.google_wake.is_set()
m.google_wake.clear(); assert call("/command", {"type": "task-sync"})[0] == 200 and m.google_wake.is_set() and len(m.google_commands) == 1
print("合格 アドオンの口が無い")

# ---- 丸いアイコンの絵
ok = m.picture_url_ok
assert ok("https://lh3.googleusercontent.com/a/abc=s96-c")
for bad in ("http://lh3.googleusercontent.com/a", "https://googleusercontent.com.evil.example/a", "https://evil.example/lh3.googleusercontent.com/a",
            "https://lh3.googleusercontent.com:8443/a", "https://x@lh3.googleusercontent.com/a", "file:///etc/passwd", "https://googleusercontent.com/a", ""):
    assert not ok(bad), bad
PNG, JPG = b"\x89PNG\r\n\x1a\n" + b"p" * 20, b"\xff\xd8\xff" + b"j" * 20
assert call("/avatar")[1] == {"kind": "none"} and call("/avatar", token="x")[0] == 401         # 何も無ければウィジェットはメールの絵
for u in ("https://evil.example/a.png", "http://lh3.googleusercontent.com/a"):              # 本物の download: 確かめた場所のほかへは行かない（通信の前に断る）
    try: m.download(u, m.picture_url_ok); assert False
    except ValueError: pass
got = []
def fake_download(url, allowed):
    got.append(url)
    if not allowed(url): raise ValueError("url")
    return files.get(url) or (_ for _ in ()).throw(ValueError("not an image"))
m.download = fake_download
files = {m.GOOGLE_G_URL: PNG}
m.google_g_loop(); assert got == [m.GOOGLE_G_URL] and call("/avatar")[1] == {"kind": "google", "type": "image/png", "data": base64.b64encode(PNG).decode()}
m.google_g_loop(); assert len(got) == 1                                                         # 一度取れば取りにいかない
picture = ["https://lh3.googleusercontent.com/a/me=s96-c"]; files[picture[0]] = JPG
m.refresh_avatar(); assert not os.path.exists(m.PHOTO_FILE) and call("/avatar")[1]["kind"] == "google" and len(got) == 1   # 前の鍵（写真の許可なし）は G
assert not any(u == g.USERINFO_URL for _, u, _ in calls)                                       # 許可が無ければ聞きにもいかない
granted[0] = g.scope("google-mail"); m.setup_done("mail"); m.mail.until = 0
m.refresh_avatar(); assert got[-1] == picture[0] and call("/avatar")[1] == {"kind": "photo", "type": "image/jpeg", "data": base64.b64encode(JPG).decode()}
assert oct(os.stat(m.PHOTO_FILE).st_mode)[-3:] == "600"
m.refresh_avatar(); assert got.count(picture[0]) == 1                                           # 1 日 1 回
picture[0] = "https://evil.example/me.png"; m.avatar_tried = 0; m.refresh_avatar(); assert call("/avatar")[1]["kind"] == "photo"   # 怪しい場所なら前の写真のまま
picture[0] = "https://lh3.googleusercontent.com/a/notimage"; files[picture[0]] = None; m.avatar_tried = 0; m.refresh_avatar(); assert call("/avatar")[1]["kind"] == "photo"
granted[0] = g.SCOPES["google-mail"]; m.mail.until = 0; m.avatar_tried = 0; m.refresh_avatar(); assert not os.path.exists(m.PHOTO_FILE) and call("/avatar")[1]["kind"] == "google"   # 許可が外れたら G
open(m.GOOGLE_G_FILE, "wb").write(b"<html>"); assert call("/avatar")[1] == {"kind": "none"}       # 画像でなければ渡さない
st, out = call("/google"); assert out["mail"]["canProfile"] is False
print("合格 丸いアイコン")

print("中継の試験 合格")
