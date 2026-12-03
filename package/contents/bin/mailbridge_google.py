"""Google（ToDo・Gmail・カレンダー）との直結。OAuth のプロジェクトは ToDo とメールで別。鍵と許可は Secret Service（KDE では KWallet）にだけ置く。消す操作は持たない。"""
import email.utils
import json
import subprocess
import time
from datetime import datetime, timedelta, timezone
import urllib.error
import urllib.parse
import urllib.request

SCOPES = {"google-tasks": "https://www.googleapis.com/auth/tasks", "google-mail": "https://www.googleapis.com/auth/gmail.modify",
          "google-calendar": "https://www.googleapis.com/auth/calendar.readonly"}
# メールは既読にするため gmail.modify（2026-12-02 本人）。作りとして読むのは差出人・件名・日時だけ、変えるのは「未読」を外すことだけ。
# 本文を読む・ごみ箱へ移す・消す処理は持たない
PROFILE = "https://www.googleapis.com/auth/userinfo.profile"
# 求めるけれど、無くても動く許可。メールは丸いアイコンに自分の写真を出すため（2026-12-03 本人）。
# 前の鍵には付いていないので、無いときは Google の G を出し、「もう少し許可する」で足してもらう
EXTRA = {"google-mail": [PROFILE]}
TOKEN_URL = "https://oauth2.googleapis.com/token"
# https://accounts.google.com/.well-known/openid-configuration の userinfo_endpoint（2026-12-03 に確かめた）
USERINFO_URL = "https://openidconnect.googleapis.com/v1/userinfo"


def scope(service: str) -> str:
    """許可の画面で求める範囲（空白区切り）"""
    return " ".join([SCOPES[service], *EXTRA.get(service, [])])


class GoogleError(Exception):
    """本文に鍵や ToDo の中身を入れない（journal に出るため）"""


def attrs(service: str, kind: str) -> list[str]:
    return ["app", "mailbridge", "service", service, "kind", kind]


def load(service: str, kind: str) -> str:
    try:
        r = subprocess.run(["secret-tool", "lookup", *attrs(service, kind)], capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        raise GoogleError("secret store unavailable") from None
    if r.returncode or not r.stdout:
        raise GoogleError(f"no {service} {kind} in the secret store")
    return r.stdout


def save(service: str, kind: str, label: str, value: str) -> None:
    subprocess.run(["secret-tool", "store", f"--label={label}", *attrs(service, kind)], input=value, text=True, check=True, timeout=60)


def client(service: str) -> dict:
    return json.loads(load(service, "client"))["installed"]


def send(req: urllib.request.Request) -> dict:
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        raise GoogleError(f"HTTP {e.code}") from None
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as e:
        raise GoogleError(type(e).__name__) from None


def token_request(data: dict) -> dict:
    return send(urllib.request.Request(TOKEN_URL, urllib.parse.urlencode(data).encode()))


class Api:
    service = api = ""

    def __init__(self):
        self.client = self.refresh = None
        self.access, self.until = "", 0.0
        self.granted = ""  # 最後に Google が答えた許可の範囲

    def token(self) -> str:
        if not self.client:
            c, r = client(self.service), load(self.service, "refresh")
            self.client, self.refresh = c, r
        if time.time() > self.until:
            try:
                t = token_request({"client_id": self.client["client_id"], "client_secret": self.client["client_secret"],
                                   "refresh_token": self.refresh, "grant_type": "refresh_token"})
            except GoogleError as e:
                if str(e) in ("HTTP 400", "HTTP 401"):  # 許可が外れた・入れ直した: 次は保管庫から読み直す
                    self.client = None
                raise
            self.access, self.until = t["access_token"], time.time() + int(t.get("expires_in", 3600)) - 120
            self.granted = t.get("scope", "")
        return self.access

    def call(self, method: str, path: str, body=None) -> dict:
        return self.call_url(method, self.api + path, body)

    def call_url(self, method: str, url: str, body=None) -> dict:
        req = urllib.request.Request(url, None if body is None else json.dumps(body).encode(), method=method)
        req.add_header("Authorization", "Bearer " + self.token())
        if body is not None:
            req.add_header("Content-Type", "application/json")
        return send(req)


class Tasks(Api):
    service, api = "google-tasks", "https://tasks.googleapis.com/tasks/v1"

    def pages(self, path: str, **q):
        while True:
            d = self.call("GET", f"{path}?{urllib.parse.urlencode(q)}")
            yield from d.get("items", [])
            if not d.get("nextPageToken"):
                return
            q["pageToken"] = d["nextPageToken"]

    def collect(self) -> dict:
        lists, out = [], []
        for l in self.pages("/users/@me/lists", maxResults=100):
            lists.append({"id": l["id"], "name": l.get("title", "")})
            for t in self.pages(f"/lists/{urllib.parse.quote(l['id'], safe='')}/tasks", maxResults=100, showCompleted="false"):
                if t.get("status") == "completed" or t.get("deleted") or not t.get("title", "").strip():
                    continue
                out.append({"id": t["id"], "listId": l["id"], "title": t["title"], "notes": t.get("notes", "")[:300],
                            "due": t.get("due", "")[:10], "dueAllDay": True})
        return {"lists": lists, "tasks": out}

    def complete(self, list_id: str, task_id: str) -> None:
        q = lambda s: urllib.parse.quote(s, safe="")
        self.call("PATCH", f"/lists/{q(list_id)}/tasks/{q(task_id)}", {"status": "completed"})

    def add(self, list_id: str, title: str, due: str) -> None:
        body = {"title": title}
        if len(due) == 10:
            body["due"] = due + "T00:00:00.000Z"
        self.call("POST", f"/lists/{urllib.parse.quote(list_id, safe='')}/tasks", body)


class Mail(Api):
    service, api = "google-mail", "https://gmail.googleapis.com/gmail/v1/users/me"
    KEEP = 30

    def __init__(self):
        super().__init__()
        self.cache: dict[str, dict] = {}  # 差出人・件名・日時は変わらない。既読だけ毎回見る
        self.account = ""

    def collect(self, label: str = "INBOX", unread_only: bool = False) -> dict:
        """label: Gmail のラベルの番号（INBOX・STARRED・IMPORTANT・Label_…）。unread_only なら未読だけ"""
        if not self.account:
            self.account = self.call("GET", "/profile").get("emailAddress", "")
        q = lambda v: urllib.parse.quote(v, safe="")
        unread = int(self.call("GET", f"/labels/{q(label)}").get("messagesUnread", 0))
        base = f"/messages?labelIds={q(label)}"
        unread_ids = {m["id"] for m in self.call("GET", f"{base}&labelIds=UNREAD&maxResults=100").get("messages", [])}
        if unread_only:
            ids = [m["id"] for m in self.call("GET", f"{base}&labelIds=UNREAD&maxResults={self.KEEP}").get("messages", [])]
        else:
            ids = [m["id"] for m in self.call("GET", f"{base}&maxResults={self.KEEP}").get("messages", [])]
        meta = "?format=metadata&metadataHeaders=From&metadataHeaders=Subject"
        for i in ids:
            if i not in self.cache:
                m = self.call("GET", f"/messages/{i}{meta}")
                h = {x["name"].lower(): x["value"] for x in m.get("payload", {}).get("headers", [])}
                name, addr = email.utils.parseaddr(h.get("from", ""))
                self.cache[i] = {"id": i, "from": name or addr, "subject": h.get("subject", ""), "date": int(m["internalDate"])}
        out = [{**self.cache[i], "date": time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime(self.cache[i]["date"] / 1000)), "read": i not in unread_ids}
               for i in ids]
        return {"unread": unread, "account": self.account, "messages": sorted(out, key=lambda m: m["date"], reverse=True)}

    def can_modify(self) -> bool:
        """前の許可（読むだけ）のままなら False。既読にするには許可を広げ直す"""
        return SCOPES[self.service] in self.granted.split()

    def can_profile(self) -> bool:
        """前の鍵には写真を読む許可が無い。そのときは G のアイコンにする"""
        return PROFILE in self.granted.split()

    def picture(self) -> str:
        """自分のプロフィール写真の URL（許可が無ければ ""）。名前やメールアドレスは使わない"""
        self.token()
        if not self.can_profile():
            return ""
        return str(self.call_url("GET", USERINFO_URL).get("picture") or "")

    def mark_read(self, ids: list[str]) -> None:
        """「未読」のラベルを外すだけ（ほかは変えない）"""
        self.token()
        if not self.can_modify():
            raise GoogleError("scope")
        self.call("POST", "/messages/batchModify", {"ids": ids, "removeLabelIds": ["UNREAD"]})

    def forget_except(self, keep: set) -> None:
        """どの見え方にも出ないメールの控えを捨てる"""
        self.cache = {i: m for i, m in self.cache.items() if i in keep}

    SYSTEM = {"INBOX": "受信トレイ", "STARRED": "スター付き", "IMPORTANT": "重要"}

    def labels(self) -> list[dict]:
        """選べるラベル: 受信トレイ・スター付き・重要と、自分で作ったラベル（名前順）"""
        got = self.call("GET", "/labels").get("labels", [])
        have = {l["id"] for l in got}
        system = [{"id": i, "name": n} for i, n in self.SYSTEM.items() if i in have or i == "INBOX"]
        mine = sorted(({"id": l["id"], "name": l.get("name", "")} for l in got if l.get("type") == "user"), key=lambda l: l["name"])
        return system + mine


class Calendar(Api):
    """読み取りだけ。形は mailbridge_ics.expand と同じ"""
    service, api = "google-calendar", "https://www.googleapis.com/calendar/v3"

    def pages(self, path: str, **q):
        while True:
            d = self.call("GET", f"{path}?{urllib.parse.urlencode(q)}")
            yield d
            if not d.get("nextPageToken"):
                return
            q["pageToken"] = d["nextPageToken"]

    def collect(self, start: datetime, end: datetime, ids: dict) -> dict:
        """ids: 名前 → 使う番号（前の ICS の設定を引き継ぐため）。読めなかったカレンダーは errors に入れる"""
        cals, events, errors = [], [], []
        for page in self.pages("/users/me/calendarList", maxResults=250):
            for c in page.get("items", []):
                if c.get("hidden") or not c.get("selected", False):
                    continue
                name = c.get("summaryOverride") or c.get("summary", "")
                cal = {"id": ids.get(name) or c["id"], "name": name, "color": c.get("backgroundColor", "")}
                cals.append(cal)
                default = [r["minutes"] for r in c.get("defaultReminders", []) if r.get("method") == "popup"]
                try:
                    for p in self.pages(f"/calendars/{urllib.parse.quote(c['id'], safe='')}/events", singleEvents="true", orderBy="startTime", maxResults=2500,
                                        timeMin=start.astimezone(timezone.utc).isoformat(), timeMax=end.astimezone(timezone.utc).isoformat()):
                        events += [e for e in (self.event(x, cal["id"], default) for x in p.get("items", [])) if e]
                except GoogleError:
                    errors.append({"id": cal["id"], "name": name})
        return {"calendars": cals, "events": events, "errors": errors}

    @staticmethod
    def event(x: dict, calendar_id: str, default: list):
        if x.get("status") == "cancelled" or any(a.get("self") and a.get("responseStatus") == "declined" for a in x.get("attendees", [])):
            return None
        s, e = x.get("start", {}), x.get("end", {})
        all_day = "date" in s
        try:
            if all_day:
                st, en = s["date"], e["date"]
                base = datetime.fromisoformat(st).astimezone()
            else:
                base = datetime.fromisoformat(s["dateTime"])
                st, en = base.astimezone(timezone.utc).isoformat(), datetime.fromisoformat(e["dateTime"]).astimezone(timezone.utc).isoformat()
        except (KeyError, ValueError):
            return None
        r = x.get("reminders", {})
        minutes = default if r.get("useDefault") else [o["minutes"] for o in r.get("overrides", []) if o.get("method") == "popup"]
        return {"id": f"{calendar_id}/{x['id']}", "calendarId": calendar_id, "title": x.get("summary", ""), "location": x.get("location", ""), "start": st, "end": en, "allDay": all_day,
                "alarms": sorted((base - timedelta(minutes=m)).astimezone(timezone.utc).isoformat() for m in minutes)}
