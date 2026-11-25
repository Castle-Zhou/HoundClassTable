import { currentAndNext, DAY_KEYS, parseSchedule, resolveEntry, type ClassEntry, type DayKey, type Schedule } from "../core/schedule";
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

/** 表格列顺序：周一 .. 周日。 */
const WEEK_DAYS: DayKey[] = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];

/** 内嵌 Web 服务的课表接口（标准 JSON）；App 未运行时回退到构建产物内的示例数据。 */
const API_URL = "/api/schedule";
const MOCK_URL = "/university.schedule.jsonc";

function el(tag: string, className?: string, text?: string): HTMLElement {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) e.textContent = text;
  return e;
}

function describeError(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

/**
 * 加载课表：优先请求本机 App 的 `/api/schedule`，成功即视为实时数据；
 * 网络错误、非 2xx 或响应无法解析时回退到 `/university.schedule.jsonc`（JSONC 示例）。
 */
export async function loadSchedule(): Promise<{ schedule: Schedule; live: boolean }> {
  try {
    const res = await fetch(API_URL);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    return { schedule: parseSchedule(await res.text()), live: true };
  } catch (apiErr) {
    try {
      const res = await fetch(MOCK_URL);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      return { schedule: parseSchedule(await res.text()), live: false };
    } catch (mockErr) {
      throw new Error(
        `实时接口不可用（${describeError(apiErr)}），示例数据也加载失败（${describeError(mockErr)}）`,
      );
    }
  }
}

function render(schedule: Schedule, now: Date, live: boolean): void {
  const app = document.getElementById("app");
  if (!app) return;
  app.textContent = "";

  const layout = schedule.timeLayouts[schedule.meta.defaultTimeLayout];
  const { week, current, currentBreak } = currentAndNext(schedule, now);
  const todayKey = DAY_KEYS[now.getDay()];

  const header = el("header", "header");
  const sourceBadge = el(
    "span",
    live ? "source-badge live" : "source-badge mock",
    live ? "实时数据" : "示例数据",
  );
  sourceBadge.title = live ? "来自本机 HoundClassTable 服务" : "未连接本机服务，展示内置示例课表";
  header.append(
    el("h1", "title", schedule.meta.name),
    el("span", "week-badge", `第 ${week} 周`),
    sourceBadge,
  );
  if (currentBreak) header.append(el("span", "break-badge", `${currentBreak.name}中`));
  app.append(header);

  const grid = el("div", "grid");
  grid.style.gridTemplateColumns = `4.5rem repeat(7, 1fr)`;

  // 表头：节次列 + 周一..周日；显式定位，数据行从第 2 行开始。
  const corner = el("div", "cell corner", "节次");
  corner.style.gridRow = "1";
  corner.style.gridColumn = "1";
  grid.append(corner);
  WEEK_DAYS.forEach((day, dayIndex) => {
    const h = el("div", "cell day-head", DAY_LABELS[day]);
    h.style.gridRow = "1";
    h.style.gridColumn = String(dayIndex + 2);
    if (day === todayKey) h.classList.add("today");
    grid.append(h);
  });

  const classEntries = layout.entries.filter((entry) => entry.type === "class");
  // 先解析每个物理 class 时间点属于哪个连堂块；只有块的锚点渲染格子。
  const resolvedByDay = new Map<DayKey, Array<ClassEntry | null>>();
  for (const day of WEEK_DAYS) {
    resolvedByDay.set(day, classEntries.map((entry) => resolveEntry(schedule, day, layout, entry, week)));
  }

  classEntries.forEach((entry, index) => {
    const row = index + 2;

    const head = el("div", "cell slot-head");
    head.style.gridRow = String(row);
    head.style.gridColumn = "1";
    head.append(el("div", "slot-name", entry.name), el("div", "slot-time", `${entry.start}–${entry.end}`));
    grid.append(head);

    WEEK_DAYS.forEach((day, dayIndex) => {
      const resolved = resolvedByDay.get(day)?.[index] ?? null;
      // 被更早的连堂块覆盖的行不再渲染，由锚点格子的 grid-row span 占位。
      if (resolved && resolved.blockStart !== entry.id) return;

      const cell = el("div", "cell class-cell");
      cell.style.gridRow = resolved ? `${row} / span ${resolved.span}` : String(row);
      cell.style.gridColumn = String(dayIndex + 2);
      if (resolved) {
        const subject = schedule.subjects[resolved.subject];
        cell.classList.add("has-class");
        cell.style.borderLeftColor = subject.color;
        cell.append(el("div", "subject-name", subject.name));
        if (resolved.location) cell.append(el("div", "meta-line", resolved.location));
        if (subject.teacher) cell.append(el("div", "meta-line", subject.teacher));
        if (current && day === todayKey && current.blockStart === resolved.blockStart) {
          cell.classList.add("current");
        }
      }
      grid.append(cell);
    });
  });

  app.append(grid);
}

async function main(): Promise<void> {
  const app = document.getElementById("app");
  if (!app) return;
  try {
    const { schedule, live } = await loadSchedule();
    render(schedule, new Date(), live);
  } catch (err) {
    app.textContent = `课表加载失败：${describeError(err)}`;
  }
}

void main();
