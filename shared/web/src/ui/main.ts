import { currentAndNext, DAY_KEYS, parseSchedule, ruleMatches, type DayKey, type Schedule } from "../core/schedule";
import "./style.css";

const DAY_LABELS: Record<DayKey, string> = {
  mon: "周一",
  tue: "周二",
  wed: "周三",
  thu: "周四",
  fri: "周五",
  sat: "周六",
  sun: "周日",
};

/** 数据源：暂时写死用 public/ 下的 mock fixture，REST 对接留待后续迭代。 */
const MOCK_URL = "/university.schedule.jsonc";

function el(tag: string, className?: string, text?: string): HTMLElement {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) e.textContent = text;
  return e;
}

function render(schedule: Schedule, now: Date): void {
  const app = document.getElementById("app");
  if (!app) return;
  app.textContent = "";

  const layout = schedule.timeLayouts[schedule.meta.defaultTimeLayout];
  const { week, current, currentBreak } = currentAndNext(schedule, now);
  const todayKey = DAY_KEYS[now.getDay()];

  const header = el("header", "header");
  header.append(
    el("h1", "title", schedule.meta.name),
    el("span", "week-badge", `第 ${week} 周`),
  );
  if (currentBreak) header.append(el("span", "break-badge", `${currentBreak.name}中`));
  app.append(header);

  const grid = el("div", "grid");
  grid.style.gridTemplateColumns = `4.5rem repeat(7, 1fr)`;

  // 表头：节次列 + 周一..周日
  grid.append(el("div", "cell corner", "节次"));
  for (const day of DAY_KEYS.slice(1).concat("sun" as DayKey)) {
    const h = el("div", "cell day-head", DAY_LABELS[day]);
    if (day === todayKey) h.classList.add("today");
    grid.append(h);
  }

  for (const entry of layout.entries) {
    if (entry.type !== "class") continue;

    const head = el("div", "cell slot-head");
    head.append(el("div", "slot-name", entry.name), el("div", "slot-time", `${entry.start}–${entry.end}`));
    grid.append(head);

    for (const day of [...DAY_KEYS.slice(1), "sun"] as DayKey[]) {
      const cell = el("div", "cell class-cell");
      const rules = schedule.grid[day]?.[entry.id] ?? [];
      const hit = rules.find((r) => ruleMatches(r, week));
      if (hit) {
        const subject = schedule.subjects[hit.subject];
        const location = hit.location ?? subject.location ?? null;
        cell.classList.add("has-class");
        cell.style.borderLeftColor = subject.color;
        cell.append(el("div", "subject-name", subject.name));
        if (location) cell.append(el("div", "meta-line", location));
        if (subject.teacher) cell.append(el("div", "meta-line", subject.teacher));
        if (current && day === todayKey && current.slot === entry.id) {
          cell.classList.add("current");
        }
      }
      grid.append(cell);
    }
  }

  app.append(grid);
}

async function main(): Promise<void> {
  const app = document.getElementById("app");
  if (!app) return;
  try {
    const res = await fetch(MOCK_URL);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const schedule = parseSchedule(await res.text());
    render(schedule, new Date());
  } catch (err) {
    app.textContent = `课表加载失败：${err instanceof Error ? err.message : String(err)}`;
  }
}

void main();
