// Mail Widget の Thunderbird 側。受信箱の状態を mailbridge（127.0.0.1 だけで待つ仲介）へ渡し、
// ウィジェットからの依頼（開く・受信箱・新規作成）を実行する。
// 鍵は設定画面で貼る（storage.local の token）。鍵の実体は ~/.config/mailbridge/token。

const BASE = "http://127.0.0.1:47819";
let token = "";
const headers = () => ({ "X-Mailbridge-Token": token, "Content-Type": "application/json" });
const ready = messenger.storage.local.get("token").then((v) => (token = v.token || ""));
messenger.storage.onChanged.addListener((changes) => {
  if (changes.token) {
    token = changes.token.newValue || "";
    push();
  }
});
const KEEP = 30; // ウィジェットへ渡す件数（大サイズでも足りる数）
const DAYS = 60;

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// 集計も送信も、返ってこないまま次の送信を塞がないように時間を切る（2026-11-13 にメールの送信が 6 日止まった）
const COLLECT_MS = 30000;
const SEND_MS = 10000;
function withTimeout(promise, ms, what) {
  let t;
  return Promise.race([
    promise,
    new Promise((_, reject) => (t = setTimeout(() => reject(new Error(`${what}: no answer in ${ms} ms`)), ms))),
  ]).finally(() => clearTimeout(t));
}
let direct = false; // mailbridge が Gmail を直に読んでいる（新着の通知も向こうが出す）
async function send(path, body) {
  const res = await fetch(`${BASE}${path}`, { method: "POST", headers: headers(), body: JSON.stringify(body), signal: AbortSignal.timeout(SEND_MS) });
  if (path === "/state") direct = !!(await res.json().catch(() => ({}))).direct;
}

async function inboxes() {
  return messenger.folders.query({ specialUse: ["inbox"] });
}

/** "Apple <no_reply@email.apple.com>" → "Apple" */
function displayName(author) {
  const m = /^\s*"?([^"<]*?)"?\s*<([^>]+)>\s*$/.exec(author || "");
  if (!m) return (author || "").trim();
  return m[1].trim() || m[2];
}

async function collect() {
  const boxes = await inboxes();
  let unread = 0;
  for (const f of boxes) unread += (await messenger.folders.getFolderInfo(f.id)).unreadMessageCount ?? 0;
  const fromDate = new Date(Date.now() - DAYS * 86400000);
  let page = await messenger.messages.query({ folderId: boxes.map((f) => f.id), fromDate });
  const all = [...page.messages];
  while (page.id) {
    page = await messenger.messages.continueList(page.id);
    all.push(...page.messages);
  }
  all.sort((a, b) => b.date - a.date);
  const accounts = await messenger.accounts.list(false);
  return {
    unread,
    account: accounts.map((a) => a.identities?.[0]?.email || a.name).find(Boolean) || "",
    messages: all.slice(0, KEEP).map((m) => ({
      id: m.id,
      from: displayName(m.author),
      subject: m.subject || messenger.i18n.getMessage("noSubject"),
      date: m.date.toISOString(),
      read: !!m.read,
    })),
  };
}

let pushing = null;
let again = false;
/** 状態を送る（続けて呼ばれたら、終わってからもう 1 回だけ送る） */
async function push() {
  if (pushing) {
    again = true;
    return pushing;
  }
  pushing = (async () => {
    do {
      again = false;
      try {
        await ready;
        if (!token) break;
        await send("/state", await withTimeout(collect(), COLLECT_MS, "collect"));
      } catch (e) {
        console.warn("mailbridge: push failed", e);
      }
    } while (again);
  })();
  await pushing;
  pushing = null;
}

async function mainWindow() {
  const wins = await messenger.windows.getAll({ windowTypes: ["normal"] });
  return wins[0];
}

async function run(cmd) {
  if (cmd.type === "open" && Number.isInteger(cmd.id)) {
    await messenger.messageDisplay.open({ messageId: cmd.id, location: "window" });
  } else if (cmd.type === "inbox") {
    const w = await mainWindow();
    if (w) await messenger.windows.update(w.id, { state: "normal", focused: true });
  } else if (cmd.type === "compose") {
    await messenger.compose.beginNew();
  } else if (cmd.type === "task-complete" && cmd.listId && cmd.id) {
    await completeTask(cmd.listId, cmd.id);
    pushTasks();
  } else if (cmd.type === "task-add" && cmd.listId && cmd.title) {
    await addTask(cmd.listId, String(cmd.title).slice(0, 500), cmd.due);
    pushTasks();
  } else if (cmd.type === "task-sync") {
    await syncTasks();
  }
}

async function pollCommands() {
  let connected = false;
  for (;;) {
    try {
      await ready;
      if (!token) throw new Error("no token");
      const res = await fetch(`${BASE}/commands`, { headers: headers() });
      if (!res.ok) throw new Error(`status ${res.status}`);
      if (!connected) {
        connected = true;
        push(); // mailbridge が起き直したら、すぐ一覧を送り直す
        if (typeof pushTasks === "function") pushTasks();
      }
      for (const cmd of await res.json()) await run(cmd).catch((e) => console.warn("mailbridge: command failed", cmd, e));
    } catch (e) {
      connected = false;
      await sleep(5000); // mailbridge が止まっている間は 5 秒おきに試す
    }
  }
}

// 新着は KDE の通知へ（Thunderbird 標準の通知は user.js で切る）。通知を押すとそのメールを別ウィンドウで開く
messenger.messages.onNewMailReceived.addListener(async (folder, list) => {
  if (!direct && folder.specialUse?.includes("inbox")) {
    for (const m of list.messages) {
      if (m.read || m.junk) continue;
      messenger.notifications.create(`mail-${m.id}`, {
        type: "basic",
        title: displayName(m.author),
        message: m.subject || messenger.i18n.getMessage("noSubject"),
        iconUrl: "icon.svg",
      });
    }
  }
  push();
});
messenger.notifications.onClicked.addListener((nid) => {
  if (!nid.startsWith("mail-")) return;
  const id = Number(nid.replace(/^mail-/, ""));
  if (Number.isInteger(id)) run({ type: "open", id });
});
messenger.messages.onUpdated.addListener((_m, changed) => {
  if ("read" in changed) push();
});
messenger.messages.onDeleted.addListener(() => push());
messenger.messages.onMoved.addListener(() => push());
messenger.folders.onFolderInfoChanged.addListener(() => push());

// 起動したらメインのウィンドウを最小化する（KWin のルールでタスクバーからは外してある）。
// 受信箱を持つアカウントがまだ無い（ログイン前の）ときは、設定できるよう出したままにする
(async () => {
  if ((await inboxes()).length === 0) return;
  const w = await mainWindow();
  if (w) await messenger.windows.update(w.id, { state: "minimized" });
})();

setInterval(push, 60000);
push();
pollCommands();


// ---- ToDo（Task Widget 用）---------------------------------------------------------------------
// Thunderbird には ToDo の標準のアドオン API がまだ無いので、Thunderbird 開発者の試験版の calendar API を ToDo だけに使う。
// Google ToDo は「Provider for Google Calendar」が Thunderbird のタスクのリストとして同期する。
// 未完了の ToDo を mailbridge に渡し、ウィジェットからの「完了」「追加」をそのまま Thunderbird に書く（すぐ Google へ届く）。

const icalStamp = (d) => d.toISOString().replace(/[-:]/g, "").replace(/\.\d+Z$/, "Z");
const unescapeText = (v) => v.replace(/\\n/gi, "\n").replace(/\\([,;\\])/g, "$1");
const escapeText = (v) => v.replace(/\\/g, "\\\\").replace(/([,;])/g, "\\$1").replace(/\r?\n/g, "\\n");

/** 期限: VALUE=DATE は日付のまま、時刻つきは ISO */
function icalDue(params, value) {
  const m = /^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?$/.exec(value);
  if (!m) return null;
  const [, y, mo, d, h, mi, s, z] = m;
  if (h === undefined) return { date: `${y}-${mo}-${d}`, allDay: true };
  const t = z ? Date.UTC(+y, mo - 1, +d, +h, +mi, +s) : new Date(+y, mo - 1, +d, +h, +mi, +s).getTime();
  return { date: new Date(t).toISOString(), allDay: false };
}

/** iCalendar の文字列から最初の VTODO を読む */
function parseTodo(ical) {
  const lines = ical.replace(/\r?\n[ \t]/g, "").split(/\r?\n/);
  const t = {};
  let inTodo = false, depth = 0;
  for (const line of lines) {
    if (line === "BEGIN:VTODO") { inTodo = true; continue; }
    if (line === "END:VTODO") break;
    if (!inTodo) continue;
    if (line.startsWith("BEGIN:")) { depth++; continue; }
    if (line.startsWith("END:")) { depth--; continue; }
    if (depth > 0) continue;
    const i = line.indexOf(":");
    if (i < 0) continue;
    const [name, ...rest] = line.slice(0, i).split(";");
    const value = line.slice(i + 1);
    if (name === "SUMMARY") t.title = unescapeText(value);
    else if (name === "DUE") t.due = icalDue(rest.join(";"), value);
    else if (name === "STATUS") t.status = value.toUpperCase();
    else if (name === "PERCENT-COMPLETE") t.percent = Number(value);
    else if (name === "COMPLETED") t.completed = true;
    else if (name === "DESCRIPTION") t.notes = unescapeText(value);
  }
  t.done = t.status === "COMPLETED" || t.percent === 100 || !!t.completed;
  return t;
}

async function taskLists() {
  if (!messenger.calendar) return [];
  return (await messenger.calendar.calendars.query({})).filter((c) => c.enabled !== false && c.capabilities?.tasks !== false && !c.readOnly);
}

async function collectTasks() {
  const lists = await taskLists();
  const tasks = [];
  for (const list of lists) {
    let items = [];
    try {
      items = await messenger.calendar.items.query({ type: "task", calendarId: list.id, returnFormat: "ical" });
    } catch (e) {
      continue; // ToDo を持たないカレンダー
    }
    for (const it of items) {
      const t = parseTodo(it.item || "");
      if (t.done) continue;
      tasks.push({
        id: it.id,
        listId: list.id,
        title: t.title || messenger.i18n.getMessage("noSubject"),
        notes: (t.notes || "").slice(0, 300),
        due: t.due?.date || "",
        dueAllDay: t.due ? t.due.allDay : true,
      });
    }
  }
  const hasTasks = new Set(tasks.map((t) => t.listId));
  return {
    lists: lists.filter((l) => hasTasks.has(l.id) || l.type === "gdata" || /task/i.test(l.name || "")).map((l) => ({ id: l.id, name: l.name, color: l.color || "" })),
    tasks,
  };
}

let tasksPushing = false;
let tasksAgain = false;
async function pushTasks() {
  if (tasksPushing) { tasksAgain = true; return; }
  tasksPushing = true;
  try {
    do {
      tasksAgain = false;
      await ready;
      if (!token || !messenger.calendar) break;
      await send("/tasks", await withTimeout(collectTasks(), COLLECT_MS, "collectTasks"));
    } while (tasksAgain);
  } catch (e) {
    console.warn("mailbridge: tasks push failed", e);
  } finally {
    tasksPushing = false;
  }
}

/** 完了にする: VTODO の STATUS / PERCENT-COMPLETE / COMPLETED を書き換えて保存する */
async function completeTask(listId, id) {
  const it = await messenger.calendar.items.get(listId, id, { returnFormat: "ical" });
  const lines = it.item.replace(/\r?\n[ \t]/g, "").split(/\r?\n/);
  const out = [];
  let inTodo = false, depth = 0;
  for (const line of lines) {
    if (line === "BEGIN:VTODO") { inTodo = true; out.push(line); continue; }
    if (inTodo && line === "END:VTODO") {
      out.push("STATUS:COMPLETED", "PERCENT-COMPLETE:100", `COMPLETED:${icalStamp(new Date())}`, line);
      inTodo = false;
      continue;
    }
    if (inTodo && line.startsWith("BEGIN:")) depth++;
    if (inTodo && line.startsWith("END:")) depth--;
    if (inTodo && depth === 0 && /^(STATUS|PERCENT-COMPLETE|COMPLETED)[;:]/.test(line)) continue;
    out.push(line);
  }
  await messenger.calendar.items.update(listId, id, { format: "ical", item: out.join("\r\n") });
}

/** 追加する（期限は "YYYY-MM-DD" か空） */
async function addTask(listId, title, due) {
  const lines = [
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//nagata1634//Mail Widget//EN", "BEGIN:VTODO",
    `UID:${crypto.randomUUID()}`, `DTSTAMP:${icalStamp(new Date())}`, `SUMMARY:${escapeText(title)}`,
  ];
  if (/^\d{4}-\d{2}-\d{2}$/.test(due || "")) lines.push(`DUE;VALUE=DATE:${due.replace(/-/g, "")}`);
  lines.push("END:VTODO", "END:VCALENDAR");
  await messenger.calendar.items.create(listId, { type: "task", format: "ical", item: lines.join("\r\n") });
}

// Google から取り直す。Provider for Google Calendar の自動更新は最短 30 分（回数の上限は利用者全体で共有）なので、
// 全リストを 5 分ごとと、ウィジェットに頼まれたときに取る（30 秒に 1 回まで）。
const SYNC_EVERY = 5 * 60000;
const SYNC_GAP = 30000;
let lastSync = 0;
async function syncTasks() {
  if (!messenger.calendar || Date.now() - lastSync < SYNC_GAP) return;
  lastSync = Date.now();
  const ids = (await taskLists()).filter((l) => l.type === "gdata").map((l) => l.id);
  if (ids.length) await messenger.calendar.calendars.synchronize(ids);
}

if (messenger.calendar) {
  setInterval(() => syncTasks().catch((e) => console.warn("mailbridge: sync failed", e)), SYNC_EVERY);
  for (const ev of ["onCreated", "onUpdated", "onRemoved"]) messenger.calendar.items[ev].addListener(() => pushTasks());
  setInterval(pushTasks, 60000);
  pushTasks();
}
