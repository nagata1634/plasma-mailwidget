#!/usr/bin/env python3
"""po/<widget>/<lang>.po → <package>/contents/locale/<lang>/LC_MESSAGES/plasma_applet_<id>.mo（msgfmt が無くても作れるように）"""
import ast, glob, os, re, struct

WIDGETS = {"mail": ("package", "dev.yuya.mailwidget"), "calendar": ("calendar-package", "dev.yuya.calendarwidget"), "task": ("task-package", "dev.yuya.taskwidget")}

def parse(path):
    entries, cur, key = [], {}, None
    for line in open(path, encoding="utf-8").read().splitlines() + [""]:
        m = re.match(r'^(msgctxt|msgid_plural|msgid|msgstr(?:\[\d+\])?) (".*")$', line)
        if m:
            if m.group(1) in ("msgctxt", "msgid") and "msgstr" in str(cur.keys()) and key and key.startswith("msgstr"):
                entries.append(cur); cur = {}
            key = m.group(1); cur[key] = ast.literal_eval(m.group(2))
        elif line.startswith('"') and key:
            cur[key] += ast.literal_eval(line)
        elif not line.strip() and cur:
            entries.append(cur); cur = {}; key = None
    out = {}
    for e in entries:
        k = e.get("msgid", "")
        if "msgctxt" in e: k = e["msgctxt"] + "\x04" + k
        if "msgid_plural" in e:
            k += "\x00" + e["msgid_plural"]
            v = "\x00".join(e[s] for s in sorted(x for x in e if x.startswith("msgstr[")))
        else:
            v = e.get("msgstr", "")
        out[k] = v
    return out

def write_mo(msgs, path):
    keys = sorted(msgs)
    ids = b"".join(k.encode() + b"\0" for k in keys)
    strs = b"".join(msgs[k].encode() + b"\0" for k in keys)
    n = len(keys); start = 7 * 4 + n * 16
    koffs, voffs, o = [], [], 0
    for k in keys: b = k.encode(); koffs.append((len(b), start + o)); o += len(b) + 1
    vstart = start + len(ids); o = 0
    for k in keys: b = msgs[k].encode(); voffs.append((len(b), vstart + o)); o += len(b) + 1
    data = struct.pack("Iiiiiii", 0x950412DE, 0, n, 7 * 4, 7 * 4 + n * 8, 0, 0)
    data += b"".join(struct.pack("ii", *x) for x in koffs) + b"".join(struct.pack("ii", *x) for x in voffs) + ids + strs
    os.makedirs(os.path.dirname(path), exist_ok=True)
    # never write into the old file: plasmashell maps it, and its texts would get mixed up until it restarts
    with open(path + ".tmp", "wb") as f: f.write(data)
    os.replace(path + ".tmp", path)

root = os.path.dirname(os.path.abspath(__file__))
for name, (pkg, wid) in WIDGETS.items():
    for po in glob.glob(os.path.join(root, "po", name, "*.po")):
        lang = os.path.basename(po)[:-3]
        dst = os.path.join(root, pkg, "contents", "locale", lang, "LC_MESSAGES", f"plasma_applet_{wid}.mo")
        write_mo(parse(po), dst); print(dst)
