"""本物の Google・KWallet には触らない。secret-tool は作り物、通信は差し替え、HOME は一時フォルダ。"""
import json, os, stat, subprocess, sys, tempfile, threading, time, urllib.request, urllib.error, urllib.parse
T = tempfile.mkdtemp(); os.environ["HOME"] = T; os.makedirs(T + "/bin")
with open(T + "/bin/secret-tool", "w") as f:
    f.write('#!/usr/bin/env python3\nimport sys,os,json\nP=os.environ["FAKE"]\nd=json.load(open(P)) if os.path.exists(P) else {}\na=[x for x in sys.argv[2:] if not x.startswith("--label")]; k="|".join(a)\n'
            'open(P+".argv","a").write(" ".join(sys.argv)+"\\n")\n'
            'if os.path.exists(P+".broken"): sys.exit(1)\n'
            'if sys.argv[1]=="store": d[k]=sys.stdin.read(); json.dump(d,open(P,"w"))\nelse:\n    v=d.get(k)\n    if v is None: sys.exit(1)\n    sys.stdout.write(v)\n')
os.chmod(T + "/bin/secret-tool", 0o755); os.environ["PATH"] = T + "/bin:" + os.environ["PATH"]; os.environ["FAKE"] = T + "/wallet"
B = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../package/contents/bin"); sys.path.insert(0, B); sys.dont_write_bytecode = True
import importlib.util, importlib.machinery
import mailbridge_google as g, mailbridge_setup as ms
net = {"token": None, "probe": None, "api": "HTTP 500"}; seen = []
def fake_send(req):
    u = req.full_url; seen.append(u)
    if u == g.TOKEN_URL:
        r = net["token"]
    elif u in ms.PROBE.values(): r = net["probe"]
    else: r = net["api"]
    if isinstance(r, str): raise g.GoogleError(r)
    return r
g.send = fake_send
l = importlib.machinery.SourceFileLoader("bridge", os.path.join(B, "mailbridge")); spec = importlib.util.spec_from_loader("bridge", l); m = importlib.util.module_from_spec(spec); l.exec_module(m)
m.GOOGLE_RETRY = 300
srv = m.ThreadingHTTPServer(("127.0.0.1", 0), m.Handler); threading.Thread(target=srv.serve_forever, daemon=True).start()
def call(path, body=None, token=None):
    r = urllib.request.Request(f"http://127.0.0.1:{srv.server_port}{path}", None if body is None else json.dumps(body).encode(), headers={"X-Mailbridge-Token": m.TOKEN if token is None else token})
    try:
        with urllib.request.urlopen(r, timeout=5) as x: return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"{}")
def until(f, sec=8):
    end = time.time() + sec
    while time.time() < end:
        if f(): return True
        time.sleep(.05)
    return False
CID, SEC = "123456789012-" + "a" * 32 + ".apps.googleusercontent.com", "TESTONLY-" + "z" * 24
def wallet(): return json.load(open(T + "/wallet")) if os.path.exists(T + "/wallet") else {}
threading.Thread(target=m.google_loop, daemon=True).start(); threading.Thread(target=m.mail_loop, daemon=True).start()
assert until(lambda: {k: m.google_state[k] for k in ("tasks", "mail")} == {"tasks": "missing", "mail": "missing"}), m.google_state     # 鍵が無い → 入力欄を出す
assert call("/google", token="x")[0] == 401 and call("/google/setup", {"service": "tasks"}, token="x")[0] == 401
for body, err in (({"service": "tasks", "client_id": "x", "client_secret": SEC}, "bad_id"), ({"service": "tasks", "client_id": CID, "client_secret": "短い"}, "bad_secret")):
    assert call("/google/setup", body) == (400, {"error": err})
assert call("/google/setup", {"service": "drive", "client_id": CID, "client_secret": SEC})[0] == 400
def go(service, **over):
    c, d = call("/google/setup", {"service": service, "client_id": " " + CID + " ", "client_secret": SEC}); assert c == 200
    u = d["url"]; q = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(u).query))
    assert u.startswith("https://accounts.google.com/") and SEC not in u and q["scope"] == g.SCOPES["google-" + service] and q["redirect_uri"].startswith("http://127.0.0.1:")
    args = {"state": q["state"], "code": "c0de", **over}; args = {k: v for k, v in args.items() if v}
    try: urllib.request.urlopen(q["redirect_uri"] + "/?" + urllib.parse.urlencode(args), timeout=5).read()
    except urllib.error.HTTPError as e: return e.code
    return 200
def setup(service): return call("/google")[1][service]["setup"]
ok_token = lambda s: {"access_token": "AT", "refresh_token": "RT", "expires_in": 3600, "scope": g.SCOPES["google-" + s]}
assert go("tasks", state="wrong") == 400 and setup("tasks")["state"] == "waiting"                    # 合言葉が違う戻りは受けない
for over, token, probe, err in (({"code": None, "error": "access_denied"}, None, None, "denied"), ({}, "HTTP 401", None, "bad_client"), ({}, "TimeoutError", None, "network"),
                                ({}, {"access_token": "AT", "scope": "x"}, None, "scope"), ({}, ok_token("tasks"), "HTTP 403", "api_off"), ({}, ok_token("tasks"), "URLError", "network")):
    net["token"], net["probe"] = token, probe
    go("tasks", **over); assert until(lambda: setup("tasks") == {"state": "error", "error": err}), (err, setup("tasks"))
    assert wallet() == {}, err                                                                       # 失敗したら何も保存しない
call("/google/setup", {"service": "mail", "client_id": CID, "client_secret": SEC}); assert setup("mail")["state"] == "waiting"; call("/google/cancel", {"service": "mail"}); assert setup("mail")["state"] == "idle"
open(T + "/wallet.broken", "w").close(); net["token"], net["probe"] = ok_token("tasks"), {}
go("tasks"); assert until(lambda: setup("tasks")["error"] == "store"); os.remove(T + "/wallet.broken")
net["api"] = {"items": [{"id": "L", "title": "リスト"}]}
go("tasks"); assert until(lambda: setup("tasks")["state"] == "done")
w = wallet(); assert sorted(k.split("|")[-1] for k in w) == ["client", "refresh"] and all("google-tasks" in k for k in w)
assert until(lambda: call("/google")[1]["tasks"]["state"] == "ok"), call("/google")                   # そのまま読み込みが始まる
assert call("/google")[1]["mail"]["state"] == "missing"                                              # 片方だけ
assert json.load(open(m.GOOGLE_FILE)) == {"tasks": True}
os.remove(T + "/wallet"); m.google.client = None; m.google.until = 0; call("/google/retry", {"service": "tasks"})
assert until(lambda: call("/google")[1]["tasks"]["state"] == "locked"), call("/google")               # 前に読めていたら、無くても入力欄は出さない
every = json.dumps(call("/google")) + open(T + "/wallet.argv").read() + open(m.GOOGLE_FILE).read() + " ".join(seen)
assert SEC not in every and "RT" not in open(T + "/wallet.argv").read().split() and "c0de" not in every   # 鍵は命令行・答え・控えに出ない
print("設定の試験 合格")
