"""iCalendar（RFC 5545）を読む小さな部品。Python の標準ライブラリと python3-dateutil（繰り返しの展開）だけを使う。

扱うもの: VEVENT の SUMMARY / LOCATION / DTSTART / DTEND / DURATION / RRULE / RDATE / EXDATE / RECURRENCE-ID /
STATUS と、その中の VALARM の TRIGGER（相対・絶対）。時刻帯は TZID を zoneinfo で解く（Google などは IANA の名前を使う）。
"""
import re
import urllib.request
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from dateutil.rrule import rrulestr

UTC = timezone.utc
LOCAL = datetime.now().astimezone().tzinfo


def fetch(url: str, timeout: int = 30) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": "mailbridge (Plasma Calendar Widget)"})
    with urllib.request.urlopen(req, timeout=timeout) as res:
        return res.read().decode("utf-8", errors="replace")


def _lines(text: str):
    """折り返しを戻し、(名前, パラメータ, 値) を順に返す"""
    for raw in re.sub(r"\r?\n[ \t]", "", text).splitlines():
        if ":" not in raw:
            continue
        head, value = raw.split(":", 1)
        # パラメータの値に ":" が入るのは "..." で囲まれたときだけ
        while head.count('"') % 2 == 1 and ":" in value:
            more, value = value.split(":", 1)
            head += ":" + more
        name, *params = head.split(";")
        p = {}
        for kv in params:
            if "=" in kv:
                k, v = kv.split("=", 1)
                p[k.upper()] = v.strip('"')
        yield name.upper(), p, value


def _components(text: str):
    """VEVENT ごとに {名前: [(パラメータ, 値)], "ALARMS": [...]} を返す。カレンダーの名前も返す"""
    events, cal_name, stack = [], "", []
    for name, params, value in _lines(text):
        if name == "BEGIN":
            stack.append(value.upper())
            if value.upper() == "VEVENT":
                events.append({"ALARMS": []})
            elif value.upper() == "VALARM" and events and "VEVENT" in stack[:-1]:
                events[-1]["ALARMS"].append({})
            continue
        if name == "END":
            if stack:
                stack.pop()
            continue
        if not stack:
            continue
        top = stack[-1]
        if top == "VCALENDAR" and name == "X-WR-CALNAME":
            cal_name = _unescape(value)
        elif top == "VEVENT":
            events[-1].setdefault(name, []).append((params, value))
        elif top == "VALARM" and events and events[-1]["ALARMS"]:
            events[-1]["ALARMS"][-1].setdefault(name, []).append((params, value))
    return cal_name, events


def _unescape(v: str) -> str:
    return re.sub(r"\\([nN,;\\])", lambda m: "\n" if m.group(1) in "nN" else m.group(1), v)


def _time(params: dict, value: str):
    """date（終日）か、時刻帯つきの datetime"""
    value = value.strip()
    if params.get("VALUE") == "DATE" or re.fullmatch(r"\d{8}", value):
        return date(int(value[:4]), int(value[4:6]), int(value[6:8]))
    dt = datetime.strptime(value[:15], "%Y%m%dT%H%M%S")
    if value.endswith("Z"):
        return dt.replace(tzinfo=UTC)
    tz = params.get("TZID")
    if tz:
        try:
            return dt.replace(tzinfo=ZoneInfo(tz))
        except (ZoneInfoNotFoundError, ValueError):
            pass
    return dt.replace(tzinfo=LOCAL)  # 浮動時刻と知らない時刻帯は、この PC の時刻とみなす


_DUR = re.compile(r"([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$")


def _duration(value: str) -> timedelta:
    m = _DUR.match(value.strip())
    if not m:
        return timedelta(0)
    sign, w, d, h, mi, s = m.groups()
    td = timedelta(weeks=int(w or 0), days=int(d or 0), hours=int(h or 0), minutes=int(mi or 0), seconds=int(s or 0))
    return -td if sign == "-" else td


def _first(ev: dict, name: str):
    v = ev.get(name)
    return v[0] if v else (None, None)


def _as_dt(t):
    """比べるための datetime（終日はその日の 0 時、この PC の時刻）"""
    return datetime(t.year, t.month, t.day, tzinfo=LOCAL) if not isinstance(t, datetime) else t


def parse_calendar(text: str) -> dict:
    name, events = _components(text)
    return {
        "name": name,
        "count": len(events),
        "recurring": sum(1 for e in events if "RRULE" in e),
        "with_alarm": sum(1 for e in events if any((_first(a, "ACTION")[1] or "").upper() != "NONE" for a in e["ALARMS"])),
    }


def expand(text: str, calendar_id: str, start: datetime, end: datetime) -> list[dict]:
    """[start, end) にかかる予定を、繰り返しを展開して返す。各予定に通知の時刻（UTC の ISO）を付ける"""
    _, events = _components(text)
    overrides = {}  # (UID, 元の開始) → 置き換えた予定
    masters = []
    for ev in events:
        uid = _first(ev, "UID")[1] or ""
        rp, rv = _first(ev, "RECURRENCE-ID")
        if rv:
            overrides[(uid, _as_dt(_time(rp, rv)).astimezone(UTC))] = ev
        else:
            masters.append(ev)

    out = []

    def emit(ev, uid, st, length):
        p, v = _first(ev, "STATUS")
        if (v or "").upper() == "CANCELLED":
            return
        en = st + length
        if _as_dt(en) <= start or _as_dt(st) >= end:
            return
        all_day = not isinstance(st, datetime)
        alarms = []
        for al in ev["ALARMS"]:
            ap, av = _first(al, "ACTION")
            if (av or "").upper() == "NONE":  # 「通知なし」の印（Apple などが書く）
                continue
            tp, tv = _first(al, "TRIGGER")
            if not tv:
                continue
            if tp.get("VALUE") == "DATE-TIME":
                at = _as_dt(_time(tp, tv))
            else:
                base = en if tp.get("RELATED") == "END" else st
                at = _as_dt(base) + _duration(tv)
            alarms.append(at.astimezone(UTC).isoformat())
        out.append({
            "id": f"{calendar_id}/{uid}/{_as_dt(st).astimezone(UTC).strftime('%Y%m%dT%H%M%SZ')}",
            "calendarId": calendar_id,
            "title": _unescape(_first(ev, "SUMMARY")[1] or ""),
            "location": _unescape(_first(ev, "LOCATION")[1] or ""),
            "start": st.isoformat() if all_day else st.astimezone(UTC).isoformat(),
            "end": en.isoformat() if all_day else en.astimezone(UTC).isoformat(),
            "allDay": all_day,
            "alarms": sorted(alarms),
        })

    for ev in masters:
        uid = _first(ev, "UID")[1] or ""
        sp, sv = _first(ev, "DTSTART")
        if not sv:
            continue
        st = _time(sp, sv)
        ep, evv = _first(ev, "DTEND")
        dp, dv = _first(ev, "DURATION")
        if evv:
            length = _time(ep, evv) - st if isinstance(st, datetime) == isinstance(_time(ep, evv), datetime) else timedelta(days=1)
        elif dv:
            length = _duration(dv)
        else:
            length = timedelta(days=1) if not isinstance(st, datetime) else timedelta(0)

        rp, rv = _first(ev, "RRULE")
        if not rv:
            emit(ev, uid, st, length)
            continue
        # 繰り返し: dateutil で展開する。終日は時刻帯なしの日付として、時刻つきは UTC にそろえて扱う
        all_day = not isinstance(st, datetime)
        def stamp(x):
            t = _time(x[0], x[1])
            if all_day:
                return f"{t:%Y%m%d}T000000" if not isinstance(t, datetime) else t.astimezone(LOCAL).strftime("%Y%m%dT000000")
            return _as_dt(t).astimezone(UTC).strftime("%Y%m%dT%H%M%SZ")
        lines = [f"RRULE:{rv}"]
        for key in ("RDATE", "EXDATE"):
            for p, v in ev.get(key, []):
                lines.append(f"{key}:" + ",".join(stamp((p, x)) for x in v.split(",")))
        if all_day:
            dtstart = datetime(st.year, st.month, st.day)
            lo = (start - length - timedelta(days=1)).astimezone(LOCAL).replace(tzinfo=None)
            hi = end.astimezone(LOCAL).replace(tzinfo=None)
        else:
            # 曜日（BYDAY）や隔週の数え方は予定自身の時刻帯で決まる。UTC にすると
            # 朝 9 時前の予定が前日（日曜）に寄り、隔週が 1 週ずれる（2026-12-03 実害）
            dtstart = st
            lo, hi = start - length - timedelta(days=1), end
            # UNTIL が時刻帯なしで書かれていても読めるように UTC にそろえる
            lines[0] = re.sub(r"UNTIL=(\d{8})(?:T(\d{6}))?Z?", lambda m: f"UNTIL={m.group(1)}T{m.group(2) or '235959'}Z", lines[0])
        try:
            rule = rrulestr("\n".join(lines), dtstart=dtstart, forceset=True, unfold=True)
            occurrences = rule.between(lo, hi, inc=True)
        except (ValueError, TypeError):
            emit(ev, uid, st, length)
            continue
        for occ in occurrences:
            if all_day:
                key = (uid, datetime(occ.year, occ.month, occ.day, tzinfo=LOCAL).astimezone(UTC))
                occ_st = occ.date()
            else:
                key = (uid, occ.astimezone(UTC))
                occ_st = occ.astimezone(st.tzinfo)
            if key in overrides:
                continue
            emit(ev, uid, occ_st, length)

    for (uid, _), ev in overrides.items():
        sp, sv = _first(ev, "DTSTART")
        if not sv:
            continue
        st = _time(sp, sv)
        ep, evv = _first(ev, "DTEND")
        dp, dv = _first(ev, "DURATION")
        length = (_time(ep, evv) - st) if evv else (_duration(dv) if dv else timedelta(0))
        emit(ev, uid, st, length)

    out.sort(key=lambda e: e["start"])
    return out
