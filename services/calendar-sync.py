#!/usr/bin/env python3
# services/calendar-sync.py
"""Read-only calendar subscriptions for the shift calendar.

services/CalendarSync.qml runs this. It fetches each subscription's ICS
file with curl (keeping a copy, its ETag and its date in the cache dir, so
an unchanged calendar costs a 304), reads the VEVENTs and prints, as one
line of JSON, every occurrence whose day falls in a window of dates:

  {"events": [{"sub": 0, "uid": "...", "title": "...", "date": "2026-12-18",
               "time": "14:30", "end": "15:30", "location": "..."}],
   "errors": [{"sub": 1, "error": "..."}]}

`time` is "" for an all-day event; days and times are local. Repeats
cover FREQ=DAILY/WEEKLY/MONTHLY/YEARLY with INTERVAL, COUNT, UNTIL, BYDAY
(weekly, and monthly as 2MO or -1FR), BYMONTHDAY and BYMONTH; EXDATE
drops an occurrence and a RECURRENCE-ID event stands in for one.

Every time comes out as local wall-clock time: UTC ones (a trailing Z) and
ones with a TZID are converted, floating ones (neither) are local as they
stand. A TZID is looked up in the system's zoneinfo; one it doesn't know is
tried as the file's own VTIMEZONE says (its X-LIC-LOCATION, else its
standard offset), then as a Windows zone name (Outlook's "Eastern Standard
Time"), and only then read as local time.

  calendar-sync.py --subs '[{"url": "https://..."}]' --cache DIR
                   --from 2026-10-01 --to 2027-12-31 [--offline]

webcal:// is read as https://. A file path (a leading ~ is home) or
file:// URL is a local .ics file, read again at every sync. Python's
standard library only.
"""

import argparse
import calendar
import datetime as dt
import hashlib
import json
import os
import re
import subprocess
import sys

try:
    from zoneinfo import ZoneInfo
except ImportError:  # pragma: no cover
    ZoneInfo = None

UTC = dt.timezone.utc
DAYS = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
# no calendar gets to spin forever on a silly rule
MAX_STEPS = 20000
# an all-day event longer than this shows on its first day only
MAX_SPAN_DAYS = 31


def fetch(url, cache, offline):
    """The calendar's text, from the network or the cache; and an error or None."""
    if url.startswith("webcal://"):
        url = "https://" + url[len("webcal://"):]
    if url.startswith("file://"):
        url = url[len("file://"):]
    if not re.match(r"^https?://", url):
        url = os.path.expanduser(url)
        try:
            with open(url, encoding="utf-8", errors="replace") as f:
                return f.read(), None
        except OSError as e:
            return None, str(e)
    os.makedirs(cache, exist_ok=True)
    base = os.path.join(cache, hashlib.sha1(url.encode()).hexdigest()[:16])
    ics, etag, part = base + ".ics", base + ".etag", base + ".part"
    err = None
    if not offline:
        cmd = ["curl", "-sSL", "--max-time", "30", "--max-filesize", "50000000",
               "-R", "-o", part, "-w", "%{http_code}", "--proto", "=https,http",
               "--etag-save", etag]
        if os.path.exists(ics):
            cmd += ["-z", ics]
            if os.path.exists(etag):
                cmd += ["--etag-compare", etag]
        try:
            r = subprocess.run(cmd + ["--", url], capture_output=True, text=True, timeout=40)
            code = r.stdout.strip()
            if r.returncode != 0:
                err = (r.stderr.strip() or f"curl exited {r.returncode}").splitlines()[-1]
            elif code == "200" and os.path.exists(part):
                os.replace(part, ics)
            elif code != "304":
                err = f"HTTP {code}"
        except (OSError, subprocess.TimeoutExpired) as e:
            err = str(e)
        if os.path.exists(part):
            os.remove(part)
    try:
        with open(ics, encoding="utf-8", errors="replace") as f:
            return f.read(), err
    except OSError:
        return None, err or "not fetched yet"


def unfold(text):
    lines = []
    for raw in text.splitlines():
        if raw[:1] in (" ", "\t") and lines:
            lines[-1] += raw[1:]
        else:
            lines.append(raw)
    return lines


def parse_line(line):
    """("DTSTART", {"TZID": "..."}, "value") from a content line."""
    # the name and parameters end at the first colon outside quotes
    quoted = False
    for i, c in enumerate(line):
        if c == '"':
            quoted = not quoted
        elif c == ":" and not quoted:
            head, value = line[:i], line[i + 1:]
            break
    else:
        return None
    parts = re.findall(r'(?:[^;"]|"[^"]*")+', head)
    if not parts:
        return None
    params = {}
    for p in parts[1:]:
        k, _, v = p.partition("=")
        params[k.upper()] = v.strip('"')
    return parts[0].upper(), params, value


def unescape(s):
    return re.sub(r"\\(.)", lambda m: "\n" if m.group(1) in "nN" else m.group(1), s)


# Outlook and Exchange name zones as Windows does: the commonest
WINDOWS_ZONES = {
    "UTC": "UTC", "GMT Standard Time": "Europe/London", "Greenwich Standard Time": "Atlantic/Reykjavik",
    "W. Europe Standard Time": "Europe/Berlin", "Central Europe Standard Time": "Europe/Budapest",
    "Central European Standard Time": "Europe/Warsaw", "Romance Standard Time": "Europe/Paris",
    "E. Europe Standard Time": "Europe/Chisinau", "FLE Standard Time": "Europe/Kyiv",
    "GTB Standard Time": "Europe/Bucharest", "Russian Standard Time": "Europe/Moscow",
    "Turkey Standard Time": "Europe/Istanbul", "Israel Standard Time": "Asia/Jerusalem",
    "South Africa Standard Time": "Africa/Johannesburg", "Arabian Standard Time": "Asia/Dubai",
    "India Standard Time": "Asia/Kolkata", "China Standard Time": "Asia/Shanghai",
    "Singapore Standard Time": "Asia/Singapore", "Tokyo Standard Time": "Asia/Tokyo",
    "Korea Standard Time": "Asia/Seoul", "AUS Eastern Standard Time": "Australia/Sydney",
    "E. Australia Standard Time": "Australia/Brisbane", "Cen. Australia Standard Time": "Australia/Adelaide",
    "W. Australia Standard Time": "Australia/Perth", "New Zealand Standard Time": "Pacific/Auckland",
    "Hawaiian Standard Time": "Pacific/Honolulu", "Alaskan Standard Time": "America/Anchorage",
    "Pacific Standard Time": "America/Los_Angeles", "Mountain Standard Time": "America/Denver",
    "US Mountain Standard Time": "America/Phoenix", "Central Standard Time": "America/Chicago",
    "Canada Central Standard Time": "America/Regina", "Eastern Standard Time": "America/New_York",
    "US Eastern Standard Time": "America/Indiana/Indianapolis", "Atlantic Standard Time": "America/Halifax",
    "Newfoundland Standard Time": "America/St_Johns", "SA Pacific Standard Time": "America/Bogota",
    "E. South America Standard Time": "America/Sao_Paulo", "Argentina Standard Time": "America/Argentina/Buenos_Aires",
    "Central Standard Time (Mexico)": "America/Mexico_City",
}
# what the file being read says of its own zones: TZID -> tzinfo
FILE_ZONES = {}


def zone(tzid):
    if not tzid:
        return None
    if tzid in FILE_ZONES:
        return FILE_ZONES[tzid]
    if ZoneInfo is None:
        return None
    for name in (tzid.strip("/"), WINDOWS_ZONES.get(tzid, "")):
        if name:
            try:
                return ZoneInfo(name)
            except Exception:
                pass
    return None


def offset(v):
    m = re.fullmatch(r"([+-])(\d{2})(\d{2})(\d{2})?", v.strip())
    if not m:
        return None
    secs = int(m.group(2)) * 3600 + int(m.group(3)) * 60 + int(m.group(4) or 0)
    return dt.timezone(dt.timedelta(seconds=-secs if m.group(1) == "-" else secs))


def file_zones(text):
    """The VTIMEZONEs whose TZID the system doesn't know, as best they can
    be had: the place they name, else their standard offset all year."""
    FILE_ZONES.clear()
    tzid = place = std = None
    part = ""
    inside = False
    for line in unfold(text):
        p = parse_line(line)
        if not p:
            continue
        name, _, value = p
        if name == "BEGIN" and value.upper() == "VTIMEZONE":
            inside, tzid, place, std = True, None, None, None
        elif not inside:
            continue
        elif name == "BEGIN":
            part = value.upper()
        elif name == "TZID":
            tzid = value
        elif name == "X-LIC-LOCATION":
            place = value
        elif name == "TZOFFSETTO" and part == "STANDARD":
            std = offset(value)
        elif name == "END" and value.upper() == "VTIMEZONE":
            inside = False
            if tzid and zone(tzid) is None:
                tz = None
                if place and ZoneInfo is not None:
                    try:
                        tz = ZoneInfo(place)
                    except Exception:
                        tz = None
                if tz is None:
                    tz = std
                if tz is not None:
                    FILE_ZONES[tzid] = tz


def parse_dt(value, params):
    """(datetime or date, all_day). A datetime is aware, or naive for local."""
    value = value.strip()
    if params.get("VALUE") == "DATE" or re.fullmatch(r"\d{8}", value):
        return dt.datetime.strptime(value[:8], "%Y%m%d").date(), True
    m = re.fullmatch(r"(\d{8})T(\d{6})(Z?)", value)
    if not m:
        raise ValueError(value)
    t = dt.datetime.strptime(m.group(1) + m.group(2), "%Y%m%d%H%M%S")
    if m.group(3):
        return t.replace(tzinfo=UTC), False
    tz = zone(params.get("TZID"))
    return (t.replace(tzinfo=tz) if tz else t), False


def events(text):
    """The VEVENTs, each as a dict of name to [(params, value)]."""
    out, cur, depth = [], None, 0
    for line in unfold(text):
        p = parse_line(line)
        if not p:
            continue
        name, params, value = p
        if name == "BEGIN":
            if value.upper() == "VEVENT" and cur is None:
                cur, depth = {}, 0
            elif cur is not None:
                depth += 1  # a VALARM inside
        elif name == "END":
            if cur is not None:
                if depth:
                    depth -= 1
                elif value.upper() == "VEVENT":
                    out.append(cur)
                    cur = None
        elif cur is not None and not depth:
            cur.setdefault(name, []).append((params, value))
    return out


def first(ev, name, default=""):
    v = ev.get(name)
    return v[0][1] if v else default


def rule(value):
    r = {}
    for part in value.split(";"):
        k, _, v = part.partition("=")
        r[k.upper()] = v.upper()
    return r


def nth_weekdays(year, month, spec):
    """The days of a month a BYDAY entry like MO, 2MO or -1FR picks."""
    m = re.fullmatch(r"([+-]?\d*)(MO|TU|WE|TH|FR|SA|SU)", spec)
    if not m:
        return []
    wd = DAYS.index(m.group(2))
    n = calendar.monthrange(year, month)[1]
    days = [d for d in range(1, n + 1) if dt.date(year, month, d).weekday() == wd]
    if not m.group(1) or m.group(1) in "+-":
        return days
    i = int(m.group(1))
    if i > 0 and i <= len(days):
        return [days[i - 1]]
    if i < 0 and -i <= len(days):
        return [days[i]]
    return []


def month_days(year, month, r, start_day):
    n = calendar.monthrange(year, month)[1]
    if "BYDAY" in r:
        days = set()
        for spec in r["BYDAY"].split(","):
            days.update(nth_weekdays(year, month, spec))
        if "BYMONTHDAY" in r:
            days &= set(month_days(year, month, {"BYMONTHDAY": r["BYMONTHDAY"]}, start_day))
        return sorted(days)
    if "BYMONTHDAY" in r:
        days = set()
        for s in r["BYMONTHDAY"].split(","):
            try:
                d = int(s)
            except ValueError:
                continue
            d = d if d > 0 else n + 1 + d
            if 1 <= d <= n:
                days.add(d)
        return sorted(days)
    return [start_day] if start_day <= n else []


def dates(start, r):
    """The rule's candidate days, in order, from the start's day on."""
    freq = r.get("FREQ")
    step = max(1, int(r.get("INTERVAL", "1") or 1))
    months = [int(m) for m in r.get("BYMONTH", "").split(",") if m.isdigit()]
    if freq == "DAILY":
        d = start
        while True:
            if not months or d.month in months:
                yield d
            d += dt.timedelta(days=step)
    elif freq == "WEEKLY":
        wds = sorted(DAYS.index(s[-2:]) for s in r.get("BYDAY", "").split(",") if s[-2:] in DAYS) or [start.weekday()]
        week = start - dt.timedelta(days=start.weekday())
        while True:
            for wd in wds:
                d = week + dt.timedelta(days=wd)
                if d >= start and (not months or d.month in months):
                    yield d
            week += dt.timedelta(weeks=step)
    elif freq == "MONTHLY":
        y, m = start.year, start.month
        while True:
            if not months or m in months:
                for day in month_days(y, m, r, start.day):
                    d = dt.date(y, m, day)
                    if d >= start:
                        yield d
            m += step
            y, m = y + (m - 1) // 12, (m - 1) % 12 + 1
    elif freq == "YEARLY":
        y = start.year
        while True:
            for m in (months or [start.month]):
                days = month_days(y, m, r, start.day) if ("BYDAY" in r or "BYMONTHDAY" in r) else (
                    [start.day] if start.day <= calendar.monthrange(y, m)[1] else [])
                for day in days:
                    d = dt.date(y, m, day)
                    if d >= start:
                        yield d
            y += step
    else:
        yield start


def local(t):
    """A start as the local wall clock."""
    if isinstance(t, dt.datetime) and t.tzinfo is not None:
        return t.astimezone().replace(tzinfo=None)
    return t


def as_utc(t):
    if isinstance(t, dt.datetime):
        return (t if t.tzinfo else t.astimezone()).astimezone(UTC)
    return dt.datetime(t.year, t.month, t.day, tzinfo=UTC)


def occurrences(ev, lo, hi):
    """(start, end) for each occurrence whose local day is in [lo, hi]."""
    start, all_day = parse_dt(first(ev, "DTSTART"), ev["DTSTART"][0][0])
    if "DTEND" in ev:
        end, _ = parse_dt(first(ev, "DTEND"), ev["DTEND"][0][0])
        length = (end - start) if type(end) is type(start) else None
    else:
        length = None
    if length is None:
        length = dt.timedelta(days=1) if all_day else dt.timedelta(0)
        if not all_day and "DURATION" in ev:
            length = duration(first(ev, "DURATION"))
    exdates = set()
    for params, value in ev.get("EXDATE", []):
        for v in value.split(","):
            try:
                exdates.add(as_utc(parse_dt(v, params)[0]))
            except ValueError:
                pass
    out = []
    rr = rule(first(ev, "RRULE")) if "RRULE" in ev else None
    if not rr:
        starts = [start]
    else:
        count = int(rr["COUNT"]) if rr.get("COUNT", "").isdigit() else None
        until = None
        if "UNTIL" in rr:
            try:
                u, _ = parse_dt(rr["UNTIL"], {})
                until = as_utc(u) if isinstance(u, dt.datetime) else as_utc(dt.datetime(u.year, u.month, u.day, 23, 59, 59))
            except ValueError:
                pass
        starts = []
        sday = start if all_day else start.date()
        for i, d in enumerate(dates(sday, rr)):
            if i > MAX_STEPS or (count is not None and count <= 0):
                break
            s = d if all_day else start.replace(year=d.year, month=d.month, day=d.day)
            if all_day:
                pass
            elif s.tzinfo is not None:
                # the same wall time on that day, in the event's zone
                s = s.replace(tzinfo=None).replace(tzinfo=start.tzinfo)
            if until is not None and as_utc(s) > until:
                break
            if count is not None:
                count -= 1
            if (local(s) if not all_day else s) > (dt.datetime.combine(hi, dt.time.max) if not all_day else hi):
                break
            starts.append(s)
    for s in starts:
        if as_utc(s) in exdates:
            continue
        ls = local(s)
        day = ls if all_day else ls.date()
        if all_day:
            span = max(1, min(MAX_SPAN_DAYS, length.days))
            for k in range(span):
                dd = day + dt.timedelta(days=k)
                if lo <= dd <= hi:
                    out.append((dd, None, None, s))
        elif lo <= day <= hi:
            out.append((day, ls, local(s + length), s))
    return out


def duration(v):
    m = re.fullmatch(r"([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?", v.strip())
    if not m:
        return dt.timedelta(0)
    w, d, h, mi, s = (int(x or 0) for x in m.groups()[1:])
    return dt.timedelta(weeks=w, days=d, hours=h, minutes=mi, seconds=s)


def expand(text, lo, hi, sub):
    file_zones(text)
    evs = events(text)
    # a RECURRENCE-ID event replaces one occurrence of its series
    moved = {}
    for ev in evs:
        if "RECURRENCE-ID" in ev:
            try:
                rid = as_utc(parse_dt(first(ev, "RECURRENCE-ID"), ev["RECURRENCE-ID"][0][0])[0])
                moved.setdefault(first(ev, "UID"), set()).add(rid)
            except ValueError:
                pass
    out = []
    for ev in evs:
        if "DTSTART" not in ev or first(ev, "STATUS").upper() == "CANCELLED":
            continue
        uid = first(ev, "UID")
        try:
            occ = occurrences(ev, lo, hi)
        except (ValueError, KeyError, OverflowError):
            continue
        series = "RECURRENCE-ID" not in ev
        for day, s, e, orig in occ:
            if series and as_utc(orig) in moved.get(uid, ()):
                continue
            out.append({
                "sub": sub,
                "uid": uid,
                "title": unescape(first(ev, "SUMMARY")).strip()[:160] or "(untitled)",
                "date": day.isoformat(),
                "time": s.strftime("%H:%M") if s else "",
                "end": e.strftime("%H:%M") if e else "",
                "location": unescape(first(ev, "LOCATION")).strip()[:160],
            })
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--subs", required=True)
    ap.add_argument("--cache", required=True)
    ap.add_argument("--from", dest="lo", required=True)
    ap.add_argument("--to", dest="hi", required=True)
    ap.add_argument("--offline", action="store_true")
    a = ap.parse_args()
    lo, hi = dt.date.fromisoformat(a.lo), dt.date.fromisoformat(a.hi)
    result = {"events": [], "errors": []}
    for i, sub in enumerate(json.loads(a.subs)):
        url = str(sub.get("url", "")).strip()
        if not url:
            continue
        text, err = fetch(url, a.cache, a.offline)
        if err:
            result["errors"].append({"sub": i, "error": err})
        if text:
            try:
                result["events"] += expand(text, lo, hi, i)
            except Exception as e:  # one bad calendar doesn't cost the rest
                result["errors"].append({"sub": i, "error": f"can't read it: {e}"})
    json.dump(result, sys.stdout, separators=(",", ":"))
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
