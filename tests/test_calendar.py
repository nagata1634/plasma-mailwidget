"""本物の Google・KWallet には触らない。保管庫は作り物、HOME は一時フォルダ。"""
import json, os, sys, tempfile, time, urllib.parse
from datetime import datetime, timedelta, timezone
T = tempfile.mkdtemp(); os.environ["HOME"] = T; sys.dont_write_bytecode = True
B = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../package/contents/bin"); sys.path.insert(0, B)
import importlib.util, importlib.machinery
import mailbridge_google as g, mailbridge_store as st
vault, closed, broken = {}, [False], [False]
def load(s, k):
    if closed[0] or (s, k) not in vault: raise g.GoogleError(f"no {s} {k} in the secret store")
    return vault[(s, k)]
def save(s, k, label, v):
    if closed[0]: raise OSError()
    vault[(s, k)] = "x" if broken[0] else v
g.load, g.save = load, save
# ---- アドレスの引っ越し
os.makedirs(T + "/.config/mailbridge"); U = "https://example.invalid/SECRETADDR"
def put(x): json.dump(x, open(st.CONF, "w"))
text = lambda: open(st.CONF).read()
put([{"id": "a", "name": "家", "url": U + "1"}, {"id": "b", "name": "仕事", "url": U + "2", "color": "#111111"}])
closed[0] = True; assert not st.migrate() and "SECRETADDR" in text()                       # 保管庫が閉じていれば、消さない
closed[0] = False; broken[0] = True; assert not st.migrate() and "SECRETADDR" in text()     # 読み返せなければ、消さない
broken[0] = False; vault.clear(); assert st.migrate() and "SECRETADDR" not in text() and oct(os.stat(st.CONF).st_mode)[-3:] == "600"
assert [c["url"] for c in st.load()] == [U + "1", U + "2"] and st.load()[1]["color"] == "#111111" and all("url" not in c for c in st.names()) and not st.migrate()
closed[0] = True; assert [c["url"] for c in st.load()] == [U + "1", U + "2"]                # 一度読めたら、閉じても続く
st._urls.clear(); assert [c["url"] for c in st.load()] == ["", ""]
before = dict(vault); 
for f in (lambda: st.save(st.load()), lambda: st.save([{"id": "c", "name": "新", "url": U}])):
    try: f(); assert False
    except st.Closed: pass
assert vault == before and "新" not in text()                                                # 読めない間は、空で上書きしない
closed[0] = False
# ---- Google
now = datetime.now().astimezone().replace(microsecond=0); day = now.date()
cals = {"items": [{"id": "me@x", "summary": "家", "selected": True, "backgroundColor": "#AA0000", "defaultReminders": [{"method": "popup", "minutes": 10}, {"method": "email", "minutes": 60}]},
                  {"id": "w@x", "summary": "W", "summaryOverride": "別名", "selected": True}, {"id": "n@x", "summary": "外", "selected": False}, {"id": "h@x", "summary": "隠", "selected": True, "hidden": True}, {"id": "bad@x", "summary": "壊", "selected": True}]}
ev = lambda i, **k: {"id": i, "status": "confirmed", "summary": i, "start": {"dateTime": (now + timedelta(hours=1)).isoformat()}, "end": {"dateTime": (now + timedelta(hours=2)).isoformat()}, **k}
E1 = {"items": [ev("t", reminders={"useDefault": True}, location="L"), ev("o", reminders={"useDefault": False, "overrides": [{"method": "popup", "minutes": 5}]}), ev("c", status="cancelled"),
                ev("d", attendees=[{"self": True, "responseStatus": "declined"}]), {"id": "broken", "start": {}, "end": {}}], "nextPageToken": "p2"}
E2 = {"items": [{"id": "all", "summary": "終日", "start": {"date": day.isoformat()}, "end": {"date": (day + timedelta(days=1)).isoformat()}, "reminders": {"useDefault": False}}]}
fail, calls = [None], []
def send(req):
    calls.append((req.get_method(), req.full_url)); u = urllib.parse.urlparse(req.full_url); q = urllib.parse.parse_qs(u.query)
    if req.full_url == g.TOKEN_URL: return {"access_token": "A", "expires_in": 3600}
    if fail[0]: raise g.GoogleError(fail[0])
    if u.path.endswith("calendarList"): return cals
    if "bad" in u.path: raise g.GoogleError("HTTP 404")
    if "me%40x" in u.path: return E2 if "pageToken" in q else E1
    return {"items": []}
g.send = send
l = importlib.machinery.SourceFileLoader("bridge", os.path.join(B, "mailbridge")); spec = importlib.util.spec_from_loader("bridge", l); m = importlib.util.module_from_spec(spec); l.exec_module(m)
ics = []
m.fetch = lambda u: ics.append(u) or u
m.expand = lambda t, cid, s, e: [{"id": cid, "calendarId": cid, "title": "ICS", "location": "", "start": now.isoformat(), "end": now.isoformat(), "allDay": False, "alarms": []}]
m.HAS_CALENDAR = True
m.refresh_calendars(); assert m.google_state["calendar"] == "missing" and [c["name"] for c in m.calendar["calendars"]] == ["家", "仕事"] and len(ics) == 2 and all("url" not in c for c in m.calendar["calendars"])   # 鍵が無ければ ICS
vault[("google-calendar", "client")] = json.dumps({"installed": {"client_id": "i", "client_secret": "s"}}); vault[("google-calendar", "refresh")] = "r"
ics.clear(); m.refresh_calendars(); c = m.calendar; by = {e["title"]: e for e in c["events"]}
assert m.google_state["calendar"] == "ok" and not ics and [x["name"] for x in c["calendars"]] == ["家", "別名", "壊"] and c["errors"] == ["壊"]
assert c["calendars"][0] == {"id": "a", "name": "家", "color": "#AA0000"}                    # 同じ名前の ICS の番号（通知などの設定）を引き継ぐ
assert sorted(by) == ["o", "t", "終日"] and by["終日"]["allDay"] and by["終日"]["start"] == day.isoformat() and by["終日"]["alarms"] == []
assert by["t"]["alarms"] == [(now + timedelta(minutes=50)).astimezone(timezone.utc).isoformat()] and by["o"]["alarms"] == [(now + timedelta(minutes=55)).astimezone(timezone.utc).isoformat()] and by["t"]["location"] == "L"
assert all(x == "GET" for x, u in calls if u != g.TOKEN_URL)                                 # 読み取りだけ
fail[0] = "URLError"; m.refresh_calendars(); assert len(m.calendar["events"]) == 3 and not ics and m.google_state["calendar"] == "error"   # しばらくは前のまま
m.gcal_ok -= m.GCAL_STALE + 1; m.refresh_calendars(); assert len(ics) == 2 and m.calendar["events"][0]["title"] == "ICS"                       # 長く読めなければ ICS
m.gcal.client = None; closed[0] = True; m.refresh_calendars(); assert m.google_state["calendar"] == "locked"; closed[0] = False
m.HAS_CALENDAR = False; fail[0] = "URLError"; m.refresh_calendars(); assert m.calendar["calendars"] == []                                       # dateutil が無くても止まらない
assert "SECRETADDR" not in json.dumps(m.calendar) + text()
print("予定の試験 合格")
# ---- ICS: 隔週・平日の繰り返しは予定の時刻帯で数える（UTC だと朝の予定が前日に寄り 1 週ずれる）
import mailbridge_ics as ics
from zoneinfo import ZoneInfo
J = ZoneInfo("Asia/Tokyo")
ICS = "\r\n".join(["BEGIN:VCALENDAR", "BEGIN:VEVENT", "UID:w@x", "SUMMARY:就業", "DTSTART;TZID=Asia/Tokyo:20260824T062500", "DTEND;TZID=Asia/Tokyo:20260824T151000",
                   "RRULE:FREQ=WEEKLY;UNTIL=20261219T000000Z;INTERVAL=2;BYDAY=MO,TU,WE,TH,FR", "EXDATE;TZID=Asia/Tokyo:20261201T062500", "END:VEVENT", "END:VCALENDAR", ""])
got = [datetime.fromisoformat(e["start"]).astimezone(J).strftime("%m/%d") for e in ics.expand(ICS, "c", datetime(2026, 11, 29, tzinfo=J), datetime(2026, 12, 13, tzinfo=J))]
assert got == ["11/30", "12/02", "12/03", "12/04"], got
print("ics ok")
