# 讀同資料夾的追溯 Markdown，覆寫 trace_dashboard.html。
# 用法：powershell -ExecutionPolicy Bypass -File .\rebuild_trace_dashboard.ps1
$ErrorActionPreference = 'Stop'
$env:TRACE_DIR = $PSScriptRoot
$env:PYTHONIOENCODING = 'utf-8'
$py = @'
import json, os, re
from pathlib import Path

root = Path(os.environ["TRACE_DIR"])

def read(name):
    return (root / name).read_text(encoding="utf-8")

def cells(line):
    raw = line.strip()
    if raw.startswith("|"):
        raw = raw[1:]
    if raw.endswith("|"):
        raw = raw[:-1]
    return [c.strip() for c in raw.split("|")]

def table_rows(text, width):
    rows = []
    for line in text.splitlines():
        if not line.strip().startswith("|"):
            continue
        if re.fullmatch(r"[\s|:-]+", line.strip()):
            continue
        cols = cells(line)
        if not cols or cols[0] in {"SRS", "Story", "Task", "Epic"}:
            continue
        if len(cols) < width:
            cols += [""] * (width - len(cols))
        if len(cols) > width:
            cols = cols[: width - 1] + ["|".join(cols[width - 1 :])]
        rows.append(cols)
    return rows

def split_ids(value):
    return [p.strip() for p in re.split(r"[、,，]", value or "") if p.strip()]

def parse_north(text):
    title = ""
    m = re.match(r"#\s+(.+)", text)
    if m:
        title = m.group(1).strip()
    sections = []
    for part in re.split(r"\n(?=## )", text):
        m = re.match(r"##\s+(.+)\n([\s\S]*)", part)
        if m:
            sections.append({"heading": m.group(1).strip(), "body": m.group(2).strip()})
    return {"title": title, "sections": sections}

def parse_srs(text):
    lines = text.splitlines()
    heads = []
    for i, line in enumerate(lines):
        m = re.match(r"^#{2,3}\s+(\d+(?:\.\d+)?)\.?\s+(.*)$", line)
        if m:
            heads.append((i, m.group(1), m.group(2).strip()))
    chapters = []
    for idx, (start, sid, title) in enumerate(heads):
        end = heads[idx + 1][0] if idx + 1 < len(heads) else len(lines)
        body = "\n".join(lines[start + 1 : end]).strip()
        chapters.append({"id": sid, "title": title, "body": body})
    return chapters

def parse_links(text):
    links = []
    for sid, clause, _rel, epics in table_rows(text, 4):
        if not re.fullmatch(r"\d+(?:\.\d+)?", sid):
            continue
        for epic in split_ids(epics):
            links.append({"srs": sid, "clause": clause, "epic": epic})
    return links

def parse_epics(text):
    epics = []
    for part in re.split(r"\n(?=## )", text):
        m = re.match(r"##\s+(E\d+)\s+(.+)", part.strip())
        if not m:
            continue
        stories = []
        for sid, title, _rel, srs, ac, dod in table_rows(part, 6):
            if not re.fullmatch(r"S\d+\.\d+", sid):
                continue
            stories.append({
                "id": sid,
                "title": title,
                "srs": split_ids(srs),
                "ac": ac,
                "dod": dod,
                "tasks": [],
            })
        epics.append({
            "id": m.group(1),
            "title": m.group(2).strip(),
            "stories": stories,
        })
    return epics

def parse_tasks(text):
    tasks = []
    for tid, title, sid, _rel, srs, ac, dod in table_rows(text, 7):
        if not re.fullmatch(r"K\d+\.\d+\.\d+", tid):
            continue
        tasks.append({
            "id": tid,
            "title": title,
            "story": sid,
            "srs": split_ids(srs),
            "ac": ac,
            "dod": dod,
        })
    return tasks

def parse_task_ticket(text):
    pairs = {}
    for tid, ticket, _title, _rel, _srs in table_rows(text, 5):
        if re.fullmatch(r"K\d+\.\d+\.\d+", tid) and re.fullmatch(r"T-\d+", ticket):
            pairs[tid] = ticket
    return pairs

def parse_tickets(text):
    found = {}
    saw_status = False
    for block in re.split(r"\n(?=### )", text):
        m = re.match(r"###\s+(?:\(((?:T-\d+\s*)+)\)\s+)?(T-\d+)\s+(.+)", block)
        if not m:
            continue
        def field(name, block=block):
            got = re.search(rf"^- {name}：(.+)$", block, re.M)
            return got.group(1).strip() if got else ""
        status = field("狀態")
        if status:
            saw_status = True
        status = {
            "未開始": "未開始",
            "待辦": "未開始",
            "執行中": "執行中",
            "進行中": "執行中",
            "完成": "已交付",
            "已交付": "已交付",
            "錯誤": "錯誤",
        }.get(status, "未開始")
        found[m.group(2)] = {
            "id": m.group(2),
            "upstream": re.findall(r"T-\d+", m.group(1) or ""),
            "title": m.group(3).strip(),
            "srs": split_ids(field("SRS")),
            "ac": field("AC"),
            "dod": field("DOD"),
            "dor": field("DOR"),
            "started": field("開始時間"),
            "status": status,
        }
    return found, not saw_status

north = parse_north(read("north_star.md"))
srs = parse_srs(read("SRS.md"))
links = parse_links(read("srs_to_epic.md"))
epics = parse_epics(read("epic_to_story.md"))
tasks = parse_tasks(read("story_to_task.md"))
pairs = parse_task_ticket(read("task_to_ticket.md"))
tickets, assumed = parse_tickets(read("tickets.md"))

by_story = {}
for task in tasks:
    by_story.setdefault(task["story"], []).append(task)
for epic in epics:
    for story in epic["stories"]:
        built = []
        for task in by_story.get(story["id"], []):
            ticket_id = pairs.get(task["id"])
            item = {
                "id": task["id"],
                "title": task["title"],
                "srs": task["srs"],
                "ac": task["ac"],
                "dod": task["dod"],
                "ticket": tickets.get(ticket_id),
            }
            built.append(item)
        story["tasks"] = built

data = {
    "north": north,
    "srs": srs,
    "links": links,
    "epics": epics,
    "meta": {"assumedStatus": assumed},
}

ticket_count = sum(
    1
    for epic in epics
    for story in epic["stories"]
    for task in story["tasks"]
    if task.get("ticket")
)
print(f"epics={len(epics)} stories={sum(len(e['stories']) for e in epics)} tickets={ticket_count} srs={len(srs)} assumed_status={assumed}")

page = r'''<!DOCTYPE html>
<html lang="zh-Hant">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>月嫂報價追溯</title>
<style>
  :root {
    --paper: #E4EEF0;
    --sheet: #F7FBFA;
    --ink: #1A3C34;
    --rule: #C5D6D2;
    --line: #8AABA3;
    --river: #1D6A8A;
    --seal: #2F7D4A;
    --wait: #8B938E;
    --serif: "PMingLiU", "MingLiU", "Songti TC", serif;
    --sans: "Microsoft JhengHei", "PingFang TC", sans-serif;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    background: linear-gradient(#F7FBFA, #E7EEF0);
    color: var(--ink);
    font-family: var(--sans);
    font-size: 1rem;
    line-height: 1.5;
  }
  a.skip:not(:focus) {
    position: absolute;
    clip-path: inset(50%);
    width: 1px;
    height: 1px;
    overflow: hidden;
    white-space: nowrap;
  }
  a.skip:focus {
    position: fixed;
    z-index: 3;
    top: 0.5rem;
    left: 0.5rem;
    background: var(--sheet);
    color: var(--ink);
    padding: 0.4rem 0.7rem;
  }
  header, main { padding: 1.25rem 1.5rem 0.5rem; }
  h1, h2, h3 { font-family: var(--serif); font-weight: 600; line-height: 1.3; margin: 0; }
  h1 { font-size: 2rem; }
  header p { max-width: 38em; margin: 0.4rem 0 0; }
  h2 { font-size: 1.35rem; margin: 0.6rem 0; }
  .chart-row { display: grid; grid-template-columns: minmax(16rem, 22rem) 1fr; gap: 1.5rem; align-items: start; }
  figure { margin: 0 0 1.25rem; }
  figcaption { font-family: var(--serif); margin-bottom: 0.5rem; }
  table { border-collapse: collapse; width: 100%; margin-top: 0.6rem; }
  th, td { text-align: start; padding: 0.2rem 0.5rem 0.2rem 0; border-bottom: 1px solid var(--rule); }
  .stack { display: flex; height: 0.85rem; background: var(--rule); margin: 0.4rem 0; }
  .seg { height: 100%; }
  .seg.wait { background: var(--wait); }
  .seg.doing { background: var(--river); }
  .seg.done { background: var(--seal); }
  .seg.error { background: #B42318; }
  .legend { display: flex; flex-wrap: wrap; gap: 0.8rem; padding: 0; margin: 0.3rem 0 0; list-style: none; }
  .legend li { display: flex; align-items: center; gap: 0.35rem; }
  .swatch { width: 0.85rem; height: 0.85rem; display: inline-block; }
  .swatch.wait { background: var(--wait); }
  .swatch.doing { background: var(--river); }
  .swatch.done { background: var(--seal); }
  .swatch.error { background: #B42318; }
  .ebar { display: grid; grid-template-columns: 18rem 1fr 2.25rem; gap: 0.4rem; align-items: center; margin: 0.28rem 0; }
  .ebar .track { background: var(--rule); height: 0.7rem; }
  .ebar .fill { background: var(--ink); height: 100%; }
  .tools { margin: 0.2rem 0 0.6rem; }
  .graph-wrap { overflow-x: auto; scroll-snap-type: x proximity; }
  .graph { position: relative; min-width: 56rem; padding: 0.2rem 0.2rem 0.4rem; background: var(--sheet); }
  .wires { position: absolute; inset: 0; width: 100%; height: 100%; pointer-events: none; }
  .cols { position: relative; z-index: 1; display: flex; gap: 0.85rem; align-items: flex-start; }
  .col { flex: 1 1 8rem; scroll-snap-align: start; }
  .col h3 { font-size: 0.95rem; margin-bottom: 0.2rem; }
  ol { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 0.1rem; }
  #cols button {
    position: relative;
    font: inherit;
    color: var(--ink);
    background: var(--sheet);
    border: 1px solid var(--rule);
    border-radius: 0.55rem;
    font-size: 0.78rem;
    line-height: 1.2;
    min-block-size: 1.5rem;
    padding: 0.08rem 0.35rem;
    text-align: start;
    width: 100%;
    box-shadow: 0 2px 0 rgba(26, 60, 52, 0.16), 0 5px 8px rgba(26, 60, 52, 0.1);
  }
  #cols button.st-todo { background: #EEF1F0; border-color: var(--wait); color: #4E5854; }
  #cols button.st-doing { background: #D6F1FA; border-color: #1D6A8A; color: #143E50; outline: 3px solid #1D6A8A; outline-offset: 2px; }
  #cols button.st-done { background: #E5F4EB; border-color: var(--seal); color: #1A4A2C; padding-inline-end: 1.35rem; }
  #cols button.st-error { background: #FDECEC; border-color: #B42318; color: #7A1A14; }
  #cols button.st-done::after {
    content: "";
    position: absolute;
    inset-inline-end: 0.45rem;
    top: 0.42rem;
    width: 0.32rem;
    height: 0.55rem;
    border-right: 2px solid var(--seal);
    border-bottom: 2px solid var(--seal);
    transform: rotate(45deg);
  }
  #cols button.is-dim { opacity: 0.38; }
  #cols button.is-sel { outline: 3px solid currentColor; outline-offset: 2px; }
  #running-note { margin: 0.15rem 0 0; font-weight: 700; }
  #running-note.is-idle { color: #4E5854; }
  #running-note.is-run { color: #1D6A8A; }
  @media (prefers-reduced-motion: no-preference) {
    #cols button { transition: transform 140ms ease-out, opacity 140ms ease-out; }
    #cols button:hover { transform: translateY(-2px); }
    #cols button:active { transform: translateY(1px); }
    #cols button.st-doing { animation: running-glow 1.2s ease-in-out infinite; }
    @keyframes running-glow {
      0%, 100% { outline-color: #1D6A8A; }
      50% { outline-color: #9AD4EA; }
    }
  }
  :where(a, button, input):focus-visible { outline: 3px solid var(--ink); outline-offset: 3px; }
  .visually-hidden:where(:not(:focus-within, :active)) {
    position: absolute;
    clip-path: inset(50%);
    overflow: hidden;
    width: 1px;
    height: 1px;
    margin: -1px;
    padding: 0;
    border: 0;
    white-space: nowrap;
  }
  #detail { padding-bottom: 3rem; }
  #detail .read { max-width: 38em; font-family: var(--serif); line-height: 1.75; }
  #focus dl { margin: 0.4rem 0 1rem; }
  #focus dt { font-family: var(--sans); margin-top: 0.45rem; }
  #focus dd { margin: 0.1rem 0 0; }
  #srs section { margin: 0 0 1.1rem; padding-top: 0.3rem; }
  #srs section.mark { background: #E7F2EF; }
  #srs p { white-space: pre-wrap; }
  .jump { display: block; width: fit-content; border: 0; border-radius: 0; background: transparent; box-shadow: none; padding: 0.15rem 0; text-decoration: underline; min-block-size: 1.5rem; transform: none; }
  footer { padding: 0 1.5rem 2rem; }
  @media (max-width: 52rem) {
    .chart-row { grid-template-columns: 1fr; }
    header, main, footer { padding-left: 1rem; padding-right: 1rem; }
  }
  @media (forced-colors: active) {
    #cols button.is-sel { outline: 3px solid Highlight; }
    :where(a, button, input):focus-visible { outline-color: Highlight; }
  }
</style>
</head>
<body>
<a class="skip" href="#detail-title">跳到說明</a>
<header>
  <h1>月嫂報價追溯</h1>
  <p>上面是圖，下面是說明。執行中的工單會把從北極星到最底層的那一條鏈點亮；點另一張執行中的工單就換一條鏈。點工單會到對應的規格條款。</p>
  <p id="running-note">無執行中</p>
</header>
<main>
  <section aria-labelledby="chart-title">
    <h2 id="chart-title">圖</h2>
    <div class="chart-row">
      <figure>
        <figcaption id="status-cap">工單狀態</figcaption>
        <div class="stack" id="status-bar" aria-hidden="true"></div>
        <ul class="legend" id="status-legend"></ul>
        <table>
          <caption>狀態張數</caption>
          <thead><tr><th scope="col">狀態</th><th scope="col">張數</th></tr></thead>
          <tbody id="status-table"></tbody>
        </table>
      </figure>
      <figure>
        <figcaption>各 Epic 的工單數</figcaption>
        <div id="epic-bars" aria-hidden="true"></div>
        <table>
          <caption>Epic 分布</caption>
          <thead><tr><th scope="col">Epic</th><th scope="col">張數</th></tr></thead>
          <tbody id="epic-table"></tbody>
        </table>
      </figure>
    </div>
    <figure>
      <figcaption>六層都在。曲線連接上下層，顏色跟節點狀態一樣。</figcaption>
      <div class="tools">
        <label><input id="branch" type="checkbox"> 只看選到的分支</label>
      </div>
      <div class="graph-wrap">
        <div class="graph" id="graph">
          <svg class="wires" id="wires" aria-hidden="true"></svg>
          <div class="cols" id="cols"></div>
        </div>
      </div>
    </figure>
  </section>
  <section id="detail" aria-labelledby="detail-title">
    <h2 id="detail-title" tabindex="-1">說明</h2>
    <div id="focus" class="read" aria-live="polite"></div>
    <div id="srs" class="read"></div>
  </section>
</main>
<footer><p id="foot"></p></footer>
<script id="payload">const DATA = __DATA__;</script>
<script>
const COLS = [["ns","北極星"],["srs","規格"],["epic","Epic"],["story","Story"],["task","Task"],["ticket","工單"]];
const nodes = [];
const edges = [];
const byId = new Map();
function addNode(node) { nodes.push(node); byId.set(node.id, node); }
addNode({ id: "ns", col: "ns", label: "北極星", kind: "ns" });
DATA.srs.forEach((c) => {
  addNode({ id: "srs:" + c.id, col: "srs", label: c.id + " " + c.title, kind: "srs", ref: c });
  edges.push(["ns", "srs:" + c.id]);
});
DATA.epics.forEach((e) => addNode({ id: "epic:" + e.id, col: "epic", label: e.id + " " + e.title, kind: "epic", ref: e }));
const seen = new Set();
DATA.links.forEach((link) => {
  const key = link.srs + ">" + link.epic;
  if (seen.has(key)) return;
  seen.add(key);
  edges.push(["srs:" + link.srs, "epic:" + link.epic]);
});
function ticketLabel(ticket) {
  const ups = Array.isArray(ticket.upstream) && ticket.upstream.length ? "(" + ticket.upstream.join(" ") + ") " : "";
  let head = ups + ticket.id;
  if ((ticket.status === "執行中" || ticket.status === "進行中") && ticket.started) {
    const raw = String(ticket.started).replace(" ", "T");
    const stamp = raw.length === 16 ? raw + ":00+08:00" : raw;
    const t = Date.parse(stamp);
    if (!Number.isNaN(t)) {
      const mins = Math.max(0, Math.floor((Date.now() - t) / 60000));
      head += " (" + mins + "分)";
    }
  }
  return head + " " + ticket.title;
}
const ticketNodes = [];
DATA.epics.forEach((e) => {
  e.stories.forEach((s) => {
    addNode({ id: "story:" + s.id, col: "story", label: s.id + " " + s.title, kind: "story", ref: s });
    edges.push(["epic:" + e.id, "story:" + s.id]);
    s.tasks.forEach((t) => {
      addNode({ id: "task:" + t.id, col: "task", label: t.id + " " + t.title, kind: "task", ref: t });
      edges.push(["story:" + s.id, "task:" + t.id]);
      if (t.ticket) {
        ticketNodes.push({ id: "ticket:" + t.ticket.id, col: "ticket", label: ticketLabel(t.ticket), kind: "ticket", ref: t.ticket, status: t.ticket.status, epic: e.id });
        edges.push(["task:" + t.id, "ticket:" + t.ticket.id]);
      }
    });
  });
});
ticketNodes.sort((a, b) => parseInt(a.ref.id.slice(2), 10) - parseInt(b.ref.id.slice(2), 10));
ticketNodes.forEach((n) => addNode(n));
const children = new Map();
const parents = new Map();
edges.forEach(([a, b]) => {
  if (!children.has(a)) children.set(a, []);
  children.get(a).push(b);
  if (!parents.has(b)) parents.set(b, []);
  parents.get(b).push(a);
});
let selected = "";
function closure(id) {
  const keep = new Set([id]);
  const down = [id];
  while (down.length) {
    const cur = down.pop();
    (children.get(cur) || []).forEach((ch) => { if (!keep.has(ch)) { keep.add(ch); down.push(ch); } });
  }
  const up = [id];
  while (up.length) {
    const cur = up.pop();
    (parents.get(cur) || []).forEach((p) => { if (!keep.has(p)) { keep.add(p); up.push(p); } });
  }
  return keep;
}
const cols = document.getElementById("cols");
COLS.forEach(([key, name]) => {
  const col = document.createElement("div");
  col.className = "col";
  const h = document.createElement("h3");
  h.textContent = name;
  const list = document.createElement("ol");
  list.dataset.col = key;
  list.setAttribute("role", "list");
  nodes.filter((n) => n.col === key).forEach((n) => {
    const li = document.createElement("li");
    li.dataset.id = n.id;
    const btn = document.createElement("button");
    btn.type = "button";
    const name = document.createElement("span");
    name.textContent = n.label;
    btn.append(name);
    btn.setAttribute("aria-pressed", "false");
    if (n.kind === "ticket") {
      const state = document.createElement("span");
      state.className = "visually-hidden";
      state.textContent = "，" + n.status;
      btn.append(state);
    }
    btn.addEventListener("click", () => choose(n.id));
    li.append(btn);
    list.append(li);
  });
  col.append(h, list);
  cols.append(col);
});
let runningId = "";
function runningTickets() {
  return nodes.filter((n) => n.kind === "ticket" && (n.status === "執行中" || n.status === "進行中"));
}
function toneOf(id, chain) {
  const node = byId.get(id);
  if (node.kind === "ticket") {
    if (node.status === "執行中" || node.status === "進行中") return "st-doing";
    if (node.status === "已交付" || node.status === "完成") return "st-done";
    if (node.status === "錯誤") return "st-error";
    return "st-todo";
  }
  if (chain && chain.has(id)) return "st-doing";
  return "st-todo";
}
function choose(id) {
  selected = id;
  const node = byId.get(id);
  if (node && node.kind === "ticket" && (node.status === "執行中" || node.status === "進行中")) runningId = id;
  paint();
  show(node);
  if (node && node.kind === "ticket") jump(node.ref.srs);
}
function show(node) {
  const box = document.getElementById("focus");
  box.replaceChildren();
  if (!node) {
    const p = document.createElement("p");
    p.textContent = "點圖上的節點。";
    box.append(p);
    return;
  }
  const dl = document.createElement("dl");
  const row = (term, value) => {
    if (!value || (Array.isArray(value) && !value.length)) return;
    const dt = document.createElement("dt");
    dt.textContent = term;
    const dd = document.createElement("dd");
    if (term === "條款" && Array.isArray(value)) {
      value.forEach((sid) => {
        const chapter = DATA.srs.find((c) => c.id === sid);
        const b = document.createElement("button");
        b.type = "button";
        b.className = "jump";
        b.textContent = chapter ? sid + " " + chapter.title : sid;
        b.addEventListener("click", () => jump([sid]));
        dd.append(b);
      });
    } else {
      dd.textContent = Array.isArray(value) ? value.join("、") : value;
    }
    dl.append(dt, dd);
  };
  if (node.kind === "ns") {
    row("標題", DATA.north.title);
    DATA.north.sections.forEach((sec) => row(sec.heading, sec.body));
  } else if (node.kind === "srs") {
    row("標題", node.ref.id + " " + node.ref.title);
    row("條款", [node.ref.id]);
    row("內文", node.ref.body);
  } else if (node.kind === "epic") {
    row("標題", node.ref.id + " " + node.ref.title);
    row("Story", String(node.ref.stories.length));
  } else if (node.kind === "story" || node.kind === "task") {
    row("標題", node.ref.id + " " + node.ref.title);
    row("條款", node.ref.srs);
    row("驗收", node.ref.ac);
    row("完成定義", node.ref.dod);
  } else if (node.kind === "ticket") {
    row("標題", node.ref.id + " " + node.ref.title);
    row("狀態", node.ref.status);
    row("條款", node.ref.srs);
    row("驗收", node.ref.ac);
    row("完成定義", node.ref.dod);
    row("開工條件", node.ref.dor);
  }
  box.append(dl);
}
function jump(ids) {
  document.querySelectorAll("#srs section").forEach((sec) => sec.classList.remove("mark"));
  ids.forEach((id) => {
    const sec = document.getElementById("srs-" + id);
    if (sec) sec.classList.add("mark");
  });
  const first = document.getElementById("srs-" + ids[0]);
  if (!first) return;
  first.scrollIntoView({ block: "start" });
  first.focus({ preventScroll: true });
}
function paint() {
  const runs = runningTickets();
  if (!runs.some((n) => n.id === runningId)) runningId = runs.length ? runs[0].id : "";
  const chain = runningId ? closure(runningId) : null;
  const keep = selected && document.getElementById("branch").checked ? closure(selected) : null;
  document.querySelectorAll("#cols li").forEach((li) => {
    const id = li.dataset.id;
    const btn = li.querySelector("button");
    btn.classList.remove("st-todo", "st-doing", "st-done", "st-error", "is-dim", "is-sel");
    btn.classList.add(toneOf(id, chain));
    const node = byId.get(id);
    const runningTicket = node && node.kind === "ticket" && (node.status === "執行中" || node.status === "進行中");
    if (chain && !chain.has(id) && !runningTicket) btn.classList.add("is-dim");
    btn.classList.toggle("is-sel", id === selected);
    btn.setAttribute("aria-pressed", id === selected ? "true" : "false");
    li.hidden = Boolean(keep && !keep.has(id));
  });
  draw();
}
function draw() {
  const graph = document.getElementById("graph");
  const svg = document.getElementById("wires");
  const width = graph.scrollWidth;
  const height = graph.scrollHeight;
  svg.setAttribute("viewBox", "0 0 " + width + " " + height);
  svg.replaceChildren();
  const origin = graph.getBoundingClientRect();
  const pos = new Map();
  document.querySelectorAll("#cols li").forEach((li) => {
    if (li.hidden) return;
    const r = li.getBoundingClientRect();
    pos.set(li.dataset.id, {
      x1: r.right - origin.left,
      y1: r.top + r.height / 2 - origin.top,
      x2: r.left - origin.left,
      y2: r.top + r.height / 2 - origin.top
    });
  });
  const runs = runningTickets();
  if (!runs.some((n) => n.id === runningId)) runningId = runs.length ? runs[0].id : "";
  const chain = runningId ? closure(runningId) : null;
  const toneColor = { "st-doing": "#1D6A8A", "st-done": "#2F7D4A", "st-todo": "#8B938E", "st-error": "#B42318" };
  edges.forEach(([a, b]) => {
    const pa = pos.get(a);
    const pb = pos.get(b);
    if (!pa || !pb) return;
    const on = Boolean(chain && chain.has(a) && chain.has(b));
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    const c = Math.max(16, (pb.x2 - pa.x1) / 2);
    path.setAttribute("d", "M " + pa.x1 + " " + pa.y1 + " C " + (pa.x1 + c) + " " + pa.y1 + ", " + (pb.x2 - c) + " " + pb.y2 + ", " + pb.x2 + " " + pb.y2);
    path.setAttribute("fill", "none");
    path.setAttribute("stroke", on ? toneColor[toneOf(b, chain)] : "#C5CBC8");
    path.setAttribute("stroke-width", on ? "2.5" : "1");
    path.setAttribute("opacity", on ? "1" : "0.35");
    svg.append(path);
  });
}
function chart() {
  const counts = { "未開始": 0, "執行中": 0, "已交付": 0, "錯誤": 0 };
  const epicCounts = new Map();
  DATA.epics.forEach((e) => epicCounts.set(e.id, { title: e.title, n: 0 }));
  nodes.forEach((n) => {
    if (n.kind !== "ticket") return;
    counts[n.status] = (counts[n.status] || 0) + 1;
    const bag = epicCounts.get(n.epic);
    if (bag) bag.n += 1;
  });
  const total = counts["未開始"] + counts["執行中"] + counts["已交付"] + counts["錯誤"];
  document.getElementById("status-cap").textContent = "工單 " + total + " 張";
  const runningNote = document.getElementById("running-note");
  const running = counts["執行中"];
  runningNote.textContent = running ? "正在執行 " + running + " 張" : "無執行中";
  runningNote.className = running ? "is-run" : "is-idle";
  const bar = document.getElementById("status-bar");
  const legend = document.getElementById("status-legend");
  const body = document.getElementById("status-table");
  bar.replaceChildren();
  legend.replaceChildren();
  body.replaceChildren();
  ["未開始", "執行中", "已交付", "錯誤"].forEach((name) => {
    const seg = document.createElement("div");
    const cls = name === "未開始" ? "wait" : name === "執行中" ? "doing" : name === "已交付" ? "done" : "error";
    seg.className = "seg " + cls;
    seg.style.width = (total ? (counts[name] / total) * 100 : 0) + "%";
    bar.append(seg);
    const li = document.createElement("li");
    const sw = document.createElement("span");
    sw.className = "swatch " + cls;
    sw.setAttribute("aria-hidden", "true");
    li.append(sw, document.createTextNode(name + " " + counts[name]));
    legend.append(li);
    const tr = document.createElement("tr");
    const th = document.createElement("th");
    th.scope = "row";
    th.textContent = name;
    const td = document.createElement("td");
    td.textContent = String(counts[name]);
    tr.append(th, td);
    body.append(tr);
  });
  const max = Math.max(1, ...[...epicCounts.values()].map((v) => v.n));
  const bars = document.getElementById("epic-bars");
  const et = document.getElementById("epic-table");
  bars.replaceChildren();
  et.replaceChildren();
  epicCounts.forEach((v, id) => {
    const row = document.createElement("div");
    row.className = "ebar";
    const name = document.createElement("span");
    name.textContent = id + " " + v.title;
    const track = document.createElement("div");
    track.className = "track";
    const fill = document.createElement("div");
    fill.className = "fill";
    fill.style.width = (v.n / max) * 100 + "%";
    track.append(fill);
    const num = document.createElement("span");
    num.textContent = String(v.n);
    row.append(name, track, num);
    bars.append(row);
    const tr = document.createElement("tr");
    const th = document.createElement("th");
    th.scope = "row";
    th.textContent = id + " " + v.title;
    const td = document.createElement("td");
    td.textContent = String(v.n);
    tr.append(th, td);
    et.append(tr);
  });
  const note = DATA.meta.assumedStatus ? "tickets.md 沒有狀態欄，全部先顯示為待辦。" : "";
  document.getElementById("foot").textContent = note ? note + " 這頁由 rebuild_trace_dashboard.ps1 產生。" : "這頁由 rebuild_trace_dashboard.ps1 產生。";
}
const srsRoot = document.getElementById("srs");
DATA.srs.forEach((c) => {
  const sec = document.createElement("section");
  sec.id = "srs-" + c.id;
  sec.tabIndex = -1;
  const h = document.createElement("h3");
  h.textContent = c.id + " " + c.title;
  const p = document.createElement("p");
  p.textContent = c.body;
  sec.append(h, p);
  srsRoot.append(sec);
});
document.getElementById("branch").addEventListener("change", paint);
window.addEventListener("resize", draw);
chart();
show(null);
paint();
const POLL_MS = 60000;
const statusMap = { "未開始": "未開始", "待辦": "未開始", "執行中": "執行中", "進行中": "執行中", "完成": "已交付", "已交付": "已交付", "錯誤": "錯誤" };
function parseTicketFile(text) {
  const found = new Map();
  text.split(/\n(?=### )/).forEach((block) => {
    const m = block.match(/^###\s+(?:\(((?:T-\d+\s*)+)\)\s+)?(T-\d+)\s+(.+)/);
    if (!m) return;
    const field = (name) => {
      const got = block.match(new RegExp("^- " + name + "：(.+)$", "m"));
      return got ? got[1].trim() : "";
    };
    const raw = field("狀態");
    found.set(m[2], {
      id: m[2],
      title: m[3].trim(),
      upstream: m[1] ? m[1].trim().split(/\s+/) : [],
      started: field("開始時間"),
      status: statusMap[raw] || "未開始"
    });
  });
  return found;
}
async function refreshTickets() {
  const res = await fetch("tickets.md?t=" + Date.now(), { cache: "no-store" });
  if (!res.ok) return;
  const live = parseTicketFile(await res.text());
  nodes.forEach((node) => {
    if (node.kind !== "ticket") return;
    const next = live.get(node.ref.id);
    if (!next) return;
    node.ref.upstream = next.upstream;
    node.ref.title = next.title;
    node.ref.status = next.status;
    node.ref.started = next.started;
    node.status = next.status;
    node.label = ticketLabel(node.ref);
    document.querySelectorAll("#cols li").forEach((li) => {
      if (li.dataset.id !== node.id) return;
      const name = li.querySelector("button > span:not(.visually-hidden)");
      if (name) name.textContent = node.label;
      const state = li.querySelector(".visually-hidden");
      if (state) state.textContent = "，" + node.status;
    });
  });
  paint();
  chart();
}
refreshTickets();
setInterval(refreshTickets, POLL_MS);
</script>
</body>
</html>
'''

page = page.replace("__DATA__", json.dumps(data, ensure_ascii=False).replace("<", "\\u003c"))
(root / "trace_dashboard.html").write_text(page, encoding="utf-8")
print("wrote", root / "trace_dashboard.html")
'@
$tmp = Join-Path $env:TEMP 'rebuild_trace_dashboard.py'
[System.IO.File]::WriteAllText($tmp, $py, [System.Text.UTF8Encoding]::new($false))
try {
  & python -X utf8 $tmp
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
  Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
}
