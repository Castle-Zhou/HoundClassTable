# 内嵌 Web 服务只读 API

> 本文档定义宿主 App 内嵌只读 HTTP 服务对外提供的数据契约，供 `shared/web` 前端与后续 Qt 桌面端复用。
> macOS 已实现（`HoundWeb` 库 + App 层 `WebServiceController`）；Qt 端待实现，行为须与本文一致。
> 课表文件本身的格式见 [`format.md`](format.md)，本文只描述 HTTP 层。

## 基础信息

| 项 | 值 |
| --- | --- |
| 基础地址 | `http://127.0.0.1:8787` |
| 监听地址 | `127.0.0.1`（仅回环，不监听局域网） |
| 端口 | 固定 `8787`；被占用时只报错，不自动换端口 |
| 鉴权 | 无 |
| 写操作 | 无，整个服务只读 |
| 数据格式 | 标准 JSON（UTF-8），**不是 JSONC**，不含注释与尾逗号 |
| 允许的方法 | `GET`、`HEAD`；其他方法返回 405 |
| 连接 | 每个请求一个连接，响应后关闭（`Connection: close`） |

所有响应固定携带以下 header：

```http
Content-Type: …
Content-Length: <实体字节数>
Cache-Control: no-cache
Connection: close
```

`HEAD` 与 `GET` 路由相同，省略 body，但 `Content-Length` 仍为对应实体的长度。

## GET /api/schedules

返回本地课表库中的课表列表，供只读页面选择要查看的课表：

```json
[
  { "id": "schedule.jsonc", "name": "2026 秋季学期课表", "semesterStart": "2026-09-01", "active": true },
  { "id": "旧课表.jsonc", "name": "旧课表", "semesterStart": "2025-09-01", "active": false }
]
```

- `200`，`Content-Type: application/json`。
- `id` 为课表库中的文件名；`name` 取自课表 `meta.name`；`active` 标记宿主 App 当前加载的课表。
- 课表尚未加载时返回 `503`。

## GET /api/schedule

返回课表，等价于把课表文件解析后的对象按标准 JSON 编码：

- 不带查询参数时返回宿主 App 当前课表，与旧行为一致。
- 可选查询参数 `id`：返回课表库中该文件名对应的课表（只读）；`id` 为空返回 `400`，不存在返回 `404`。
- 状态码 `200`，`Content-Type: application/json`。
- 顶层字段与 [`format.md`](format.md) 一致：`formatVersion`、`meta`、`timeLayouts`、`dayLayouts`、`subjects`、`grid`。
- 可选字段遵循 format.md 的省略语义：`dayLayouts` 为空时省略；规则与时间点中取默认值的可选字段（`weekParity`、`span`、`location`、`interruptsSpan`、科目的 `shortName` / `teacher` / `location`）省略。
- 数据来自 App 当前内存中的课表；保存或外部改动重载后，下一次请求即返回新内容，无需重启服务。

示例（省略部分时间点与格子规则）：

```json
{
  "formatVersion": 2,
  "meta": {
    "name": "2025 秋季学期",
    "semesterStart": "2025-09-01",
    "defaultTimeLayout": "regular"
  },
  "timeLayouts": {
    "regular": {
      "name": "常规作息",
      "entries": [
        { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" },
        { "id": "lunch", "name": "午餐", "type": "break", "start": "11:40", "end": "13:30" }
      ]
    }
  },
  "subjects": {
    "math": { "name": "数学", "shortName": "数", "color": "#4C6FFF" }
  },
  "grid": {
    "mon": {
      "p1": [ { "weeks": "1-16", "subject": "math" } ]
    }
  }
}
```

课表尚未加载时返回 `503`（见「错误」）。

## GET /api/now

返回指定时刻的周次与当前课/下一课，body 为 `NowResult`：

```json
{
  "week": 13,
  "current": {
    "slot": "p5",
    "slotName": "第5节",
    "blockStart": "p5",
    "span": 1,
    "subject": "math",
    "location": "A101"
  },
  "currentBreak": null,
  "next": null
}
```

- `200`，`Content-Type: application/json`。
- 判定语义（周次、当天时间表、覆盖解析、下一课不跨天等）完全遵循 [`format.md`](format.md) 的「当前课 / 下一课的判定语义」。
- `current` / `currentBreak` / `next` 即使为 null 也显式输出；`current` / `next` 的 `location` 解析不到时为 null。
- 可选查询参数 `id`：指定课表文件名；省略时使用当前课表。`id` 为空返回 `400`，不存在返回 `404`。
- 可选查询参数 `at`：带时区的 ISO 8601 日期时间，如 `2026-11-25T14:45:00+08:00`。允许省略小数秒。
  - 省略时使用服务器当前本地时间（精确到分钟求值）。
  - 服务端使用 `at` 字符串自带的时区偏移换算墙钟时间，与调用方给出的时刻一致，不受宿主时区影响。
  - 格式非法或缺时区偏移时返回 `400`。

示例：

```sh
curl 'http://127.0.0.1:8787/api/now?at=2026-11-25T14:45:00%2B08:00'
```

课表尚未加载时返回 `503`。

## GET /api/health

存活探测，固定返回：

- `200`，`Content-Type: application/json`。
- body：`{"status":"ok"}`。

不依赖课表是否加载，可用于判断服务是否就绪。

## 静态资源

- 除 `/api` 与 `/api/*` 外的所有 GET/HEAD 路径按静态文件处理，根目录由 App 侧的 web root 解析决定（见 [`runtime.md`](runtime.md)）。
- `/` 映射到根目录的 `index.html`；其余路径映射到同名文件。
- 不做 SPA fallback：不存在的文件、目录、包含 `..` 的路径段一律 `404`。
- web root 未解析到时服务仍启动，静态路径全部 `404`，API 不受影响。

## 错误

错误响应 body 为 `text/plain; charset=utf-8` 的单行提示，不含 JSON 错误对象。

| 状态码 | 场景 |
| --- | --- |
| `400` | 请求行或 header 非法；请求头超过 64 KiB；`/api/now` 的 `at` 无法解析为带时区的 ISO 8601；`id` 为空 |
| `404` | 未知 `/api/*` 路径；`/api/schedule` 或 `/api/now` 指定了不存在的课表 `id`；静态文件不存在或路径非法 |
| `405` | 使用 `GET` / `HEAD` 以外的方法；响应带 `Allow: GET, HEAD` |
| `500` | 读取静态文件失败；`/api/now` 求值失败 |
| `503` | 课表尚未加载（`/api/schedules`、`/api/schedule`、`/api/now`） |

## 与其他端的关系

- `shared/web` 的只读页面优先请求 `/api/schedules` 与 `/api/schedule`，支持通过下拉框只读切换本地课表，失败时回退内置示例数据。
- 后续 Qt 桌面端的内嵌服务应提供相同的基础地址、路由、状态码与 JSON 形状；端口如无冲突保持 `8787`。
- 服务不提供任何写接口；编辑始终在各端原生 UI 内完成。
