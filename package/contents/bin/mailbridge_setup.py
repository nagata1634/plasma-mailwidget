"""ウィジェットの欄に入れたクライアント ID とシークレットで Google の許可を取る。
許可が取れて、実際に読めることまで確かめてから、はじめて Secret Service（KDE では KWallet）に保存する。途中のものは残さない。
鍵の値は、答え・記録・命令行のどこにも出さない。"""
import base64
import hashlib
import json
import re
import secrets
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

import mailbridge_google as g

AUTH = "https://accounts.google.com/o/oauth2/v2/auth"
PROBE = {"google-tasks": "https://tasks.googleapis.com/tasks/v1/users/@me/lists?maxResults=1",
         "google-mail": "https://gmail.googleapis.com/gmail/v1/users/me/profile",
         "google-calendar": "https://www.googleapis.com/calendar/v3/users/me/calendarList?maxResults=1"}
ID = re.compile(r"\d{6,20}-[a-z0-9]{16,64}\.apps\.googleusercontent\.com")
SECRET = re.compile(r"[A-Za-z0-9_\-]{16,120}")
WAIT = 600


def check_input(client_id, client_secret):
    """形だけ見る。おかしければ理由の名前、よければ None"""
    if not isinstance(client_id, str) or not ID.fullmatch(client_id):
        return "bad_id"
    if not isinstance(client_secret, str) or not SECRET.fullmatch(client_secret):
        return "bad_secret"
    return None


class Setup:
    """サービス 1 つ分。start() は許可の URL を返し、裏で許可を待つ。state: idle / waiting / error / done"""

    def __init__(self, service, on_done=lambda: None):
        self.service, self.on_done = service, on_done
        self.lock = threading.Lock()
        self.run = None
        self.state, self.error = "idle", ""

    def status(self):
        with self.lock:
            return {"state": self.state, "error": self.error}

    def cancel(self):
        with self.lock:
            run, self.run = self.run, None
            self.state, self.error = "idle", ""
        if run:
            run["stop"] = True

    def start(self, client_id, client_secret):
        self.cancel()
        run = {"stop": False, "got": {}, "state": secrets.token_urlsafe(24), "verifier": secrets.token_urlsafe(64),
               "client": {"client_id": client_id, "client_secret": client_secret}}

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):
                q = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(self.path).query))
                ok = secrets.compare_digest(q.get("state", ""), run["state"])
                if ok and ("code" in q or "error" in q) and not run["got"]:
                    run["got"].update(q)
                text = ("許可を受け取りました。この画面は閉じて、ウィジェットを見てください。" if ok and "code" in q else "許可を受け取れませんでした。").encode()
                self.send_response(200 if ok else 400)
                self.send_header("Content-Type", "text/plain; charset=utf-8")
                self.end_headers()
                self.wfile.write(text)

        srv = HTTPServer(("127.0.0.1", 0), H)
        srv.timeout = 1
        run["redirect"] = f"http://127.0.0.1:{srv.server_port}"
        with self.lock:
            self.run, self.state, self.error = run, "waiting", ""
        threading.Thread(target=self._wait, args=(srv, run), daemon=True).start()
        challenge = base64.urlsafe_b64encode(hashlib.sha256(run["verifier"].encode()).digest()).rstrip(b"=").decode()
        return AUTH + "?" + urllib.parse.urlencode({
            "client_id": client_id, "redirect_uri": run["redirect"], "response_type": "code", "scope": g.SCOPES[self.service], "state": run["state"],
            "code_challenge": challenge, "code_challenge_method": "S256", "access_type": "offline", "prompt": "consent"})

    def _wait(self, srv, run):
        end = time.time() + WAIT
        try:
            while not run["got"] and not run["stop"] and time.time() < end:
                srv.handle_request()
        finally:
            srv.server_close()
        if run["stop"]:
            run["client"] = None
            return
        error = ""
        try:
            error = self._finish(run)
        except Exception as e:  # 何が起きても、待ったままにしない
            error = str(e) if str(e) in ("HTTP 403",) else "network" if isinstance(e, g.GoogleError) else type(e).__name__
        run["client"] = None
        with self.lock:
            if self.run is not run:
                return
            self.run, self.state, self.error = None, "error" if error else "done", error
        if not error:
            self.on_done()

    def _finish(self, run):
        got, c = run["got"], run["client"]
        if "code" not in got:
            return "denied" if got.get("error") == "access_denied" else "timeout" if not got else "refused"
        try:
            t = g.token_request({**c, "code": got["code"], "code_verifier": run["verifier"], "grant_type": "authorization_code", "redirect_uri": run["redirect"]})
        except g.GoogleError as e:
            return {"HTTP 401": "bad_client", "HTTP 400": "bad_client"}.get(str(e), "network")
        if "refresh_token" not in t or g.SCOPES[self.service] not in t.get("scope", "").split():
            return "scope"
        req = urllib.request.Request(PROBE[self.service], headers={"Authorization": "Bearer " + t["access_token"]})
        try:
            g.send(req)
        except g.GoogleError as e:
            return "api_off" if str(e) == "HTTP 403" else "network"
        if run["stop"]:
            return "denied"
        try:
            g.save(self.service, "client", f"KDE widget: {self.service} client", json.dumps({"installed": c}))
            g.save(self.service, "refresh", f"KDE widget: {self.service} refresh token", t["refresh_token"])
        except Exception:
            return "store"
        return ""
