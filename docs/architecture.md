# HoundClassTable 架构设计

## 概述

HoundClassTable 是一个跨平台课程表应用。核心设计取舍：

- **存储格式为 JSONC**（JSON + 注释），单文件 `schedule.jsonc`，人类可读、可手改。
- **内核不共享**。各平台用自己的原生技术栈实现解析与周次计算，没有跨平台核心库。
- **唯一契约**是 [`format.md`](format.md) 格式规范，加上 `shared/fixtures/` 测试语料。各端内核用同一批 fixtures + `expected.json` 做单测，以此保证行为一致。
- 跨端同步走 **WebDAV**，课表文件本身即同步单元，无服务端组件。

## 两类用户

1. **高中生 / 教室大屏**
   - 设备：Windows 大屏触屏设备，固定在教室里。
   - 形态：Qt 桌面端的**大屏模式**（`--kiosk`），全屏、只读、触屏友好大字号。
   - 需求：当前课高亮、自动刷新。高中课表每周固定，是大学场景的子集（不需要周次范围规则也能表达）。
2. **大学生 / 教师**
   - 设备：个人设备（mac / PC / Android）。
   - 需求：教室与教师信息、复杂周次规则——同一节课在不同周次范围上可以是不同的课（如 1–8 周 A 课、9–16 周 B 课）、单双周轮换。
   - 关键机制：`meta.semesterStart` 标记学期第一周内的任意一天，读取端对齐到该周周一后把"今天"映射到"第几周"，再按周次规则匹配格子。语义见 [`format.md`](format.md)。

## 总体架构

```mermaid
flowchart TB
    subgraph contract[跨端契约]
        spec[docs/format.md<br>格式规范]
        fixtures[shared/fixtures<br>测试语料 + expected.json]
    end

    subgraph mac[macOS · SwiftUI]
        macApp[App<br>GUI 编辑]
        macMenu[菜单栏<br>NSStatusItem + NSMenu]
        macWidget[WidgetKit 小组件<br>App Group 共享文件]
        macCli[houndctl<br>CLI helper]
        macServer[内嵌 Web 服务<br>Network.framework · 只读 REST]
        macSync[WebDAV 同步<br>URLSession]
    end

    subgraph desktop[Windows / Linux · Qt6 C++]
        core[core 静态库<br>解析 / 周次计算]
        app[app<br>GUI 编辑器 + Bar + 托盘]
        kiosk[大屏模式<br>app --kiosk 全屏只读]
        cli[houndctl<br>CLI 二进制]
        server[server<br>QHttpServer · 只读 REST]
        deskSync[WebDAV 同步<br>QNetworkAccessManager]
        core --> app
        core --> cli
        core --> server
    end

    subgraph android[Android · Kotlin]
        aApp[Compose<br>查看 + 周次规则编辑]
        aWidget[Glance 小组件<br>当前/下一节课含教室]
        aParse[kotlinx-serialization<br>allowComments=true]
        aSync[WebDAV<br>OkHttp]
    end

    subgraph web[shared/web]
        webApp[Vite + vanilla TS<br>只读课表网格]
    end

    file[(schedule.jsonc<br>JSONC 单文件)]
    dav{{WebDAV 远端}}

    spec -.约束.-> mac
    spec -.约束.-> desktop
    spec -.约束.-> android
    fixtures -.单测.-> mac
    fixtures -.单测.-> desktop
    fixtures -.单测.-> android
    file --> mac & desktop & android
    macSync & deskSync & aSync --> dav
    webApp -- 构建产物被内嵌 --> macServer
    webApp -- 构建产物被内嵌 --> server
    webApp -- 只读 REST --> macServer
    webApp -- 只读 REST --> server
```

## 仓库布局

monorepo，顶层目录：

```
docs/             设计与契约文档（本目录）
shared/
  fixtures/       跨端测试语料：示例课表 + expected.json
  web/            Vite + vanilla TS 只读前端，产物被各桌面端内嵌
mac/              macOS SwiftUI 工程
desktop/          Windows/Linux Qt6 工程
android/          Android Kotlin 工程
```

## 各端要点

### macOS（mac/）

完整原生 SwiftUI App，功能最全：

- **GUI 编辑**：课表、时间槽、科目、周次规则的完整编辑。
- **菜单栏**：NSStatusItem + NSMenu。顶部当前课/下一节状态为自定义视图（含连堂分段进度），其余课程列表与操作均为原生菜单项。
- **WidgetKit 小组件**：通过 App Group 共享课表文件。
- **CLI**：`houndctl` helper，输出当前/下一节课的 JSON。
- **内嵌 Web 服务**：`HoundWeb` 库（Network.framework `NWListener`）固定监听 `127.0.0.1:8787`，托管 `shared/web` 构建产物，提供只读 REST：`GET /api/schedule`、`GET /api/now`、`GET /api/health`；无鉴权，契约见 [`api.md`](api.md)。App 层 `WebServiceController` 实现数据源并在退出时停服。
- **WebDAV 同步**：URLSession。

### Windows / Linux（desktop/）

Qt6 + C++，分层结构：

- **core 静态库**：JSONC 解析、周次计算、当前/下一课判定。app、cli、server 都链接它，行为单测打在 core 上。
- **app**：GUI 编辑器 + Bar（无边框置顶窗口）+ QSystemTrayIcon 托盘。
- **大屏模式**：`app --kiosk`，全屏、只读、触屏友好大字号、定时刷新。面向教室大屏。
- **cli**：`houndctl` 二进制，契约与 mac 版一致。
- **server**：QHttpServer 内嵌，只读 REST 契约见 [`api.md`](api.md)（`GET /api/schedule`、`GET /api/now`、`GET /api/health`），行为与 mac 一致。
- **WebDAV 同步**：QNetworkAccessManager。
- **Linux Bar 注意**：需分别处理 X11 / Wayland 的窗口置顶差异。

### Android（android/）

Kotlin：

- **Compose**：查看 + 编辑，含周次规则编辑。
- **Glance 小组件**：当前/下一节课，含教室。
- **解析**：kotlinx-serialization JSON，`allowComments = true` 直接消费 JSONC。
- **WebDAV**：OkHttp。

### shared/web（shared/web/）

- Vite + vanilla TS，无框架，**只读**前端。
- 功能：课表网格、当前课高亮、教室/教师展示。
- 构建产物被 mac 端和 desktop 端的内嵌服务托管。
- 数据来源是各端内嵌服务的只读 REST，与原生端走同一套契约（见 [`api.md`](api.md)）；接口不可用时回退内置示例课表。

### shared/fixtures（shared/fixtures/）

- 两份示例课表（高中单双周、大学周次范围）+ `expected.json` 期望结果。
- 各端内核单测加载 fixtures，按 `expected.json` 的 `at` 时刻求值并比对，保证跨端行为一致。详见 [`shared/fixtures/README.md`](../shared/fixtures/README.md)。

## 实施状态

已实现：

- `docs/format.md`（v2）、`docs/runtime.md` 定稿。v2 将时间表与课程表分离，时间点使用稳定 id，支持 break、多套作息、连堂（`span` / `interruptsSpan`）与按星期/周次选择时间表（`dayLayouts`）。
- `shared/fixtures`：两份示例课表 + `expected.json`（31 个 case）+ 非法跨大课间负向语料。
- 四端最小内核：JSONC 解析、时间表解析、按天选择时间表、周次计算、当前课/下一课/当前休息/连堂覆盖求值；fixtures 31 个 case，四端均通过 31/31。
- `mac/` 只读展示 + 编辑器：默认路径与首次启动示例、文件/目录监听与防抖重载、课表网格（连堂合并渲染）、当前课高亮、周次导航、菜单栏状态面板（当前课进度/下一节/今日结束）；支持格子规则编辑、科目管理、时间表时间轴编辑、按星期设置时间表规则、快速排课、连堂 span 校验、规范化 JSONC 保存与外部修改冲突检测。
- `mac/` 内嵌只读 Web 服务：`HoundWeb` 监听 `127.0.0.1:8787`，提供 `GET /api/schedule`、`GET /api/now`、`GET /api/health`，托管 `shared/web/dist` 静态资源；菜单栏可打开浏览器视图，App 退出时停服。契约见 [`api.md`](api.md)。
- 数据层与 WebDAV 同步：三端内核使用同一套同步算法，以整个 `schedule.jsonc` 为同步单元，双端修改时拒绝自动覆盖；配置保存在课表同目录的 `sync.jsonc`，密码分别使用系统钥匙串、Android Keystore 或环境变量。契约见 [`runtime.md`](runtime.md)。
  - mac/：菜单栏「立即同步」「同步设置…」、保存后自动同步、冲突时选择上传/下载；`houndctl sync` 支持强制方向与 JSON 输出。
  - desktop/：`desktop/core` 提供路径解析、`QSaveFile` 原子写入、同步算法与 Qt Network WebDAV 客户端；`houndctl sync` 可用。
  - android/：`:core` 提供 `ScheduleFileStore`、同步算法与 OkHttp WebDAV 客户端；App 使用应用私有目录与 Keystore 密码存储，提供同步设置与冲突选择。
- `desktop/`：core 静态库、占位 GUI、`houndctl` CLI（`now` / `sync`）、CTest。
- `android/`：`:core` 内核、序列化/编辑 API、`ScheduleFileStore` 与 WebDAV 同步；Compose 周课表网格（周次切换、当前课高亮、连堂/多作息）、查看/编辑模式、只读课程详情、格子规则编辑、科目管理、时间表编辑、按星期时间表规则、保存冲突处理与同步设置；横屏与阔折叠适配（紧凑顶栏/网格、内屏两栏详情与编辑）。
- `shared/web/`：Vite + TS 只读课表页，优先请求内嵌服务 `/api/schedule`，失败回退示例数据；支持 break 状态展示。
- macOS 与 Android 跟随系统浅色/深色外观：macOS 使用语义色并校正深色卡片对比；Android 使用 Material 3 dark scheme、夜间窗口主题和对应的系统栏图标样式。

[todo]：

- [todo] mac/：WidgetKit 小组件、App Group 课表共享、App 图标。
- [todo] desktop/：GUI 编辑器、Bar、`--kiosk` 大屏模式、内嵌 Web 服务、GUI 同步设置与系统凭据存储；Linux X11/Wayland 置顶适配；长期文件监听。
- [todo] android/：Glance 小组件、快速排课、长期文件监听、课表导出。
- [todo] shared/web/：Qt 端内嵌服务对接（mac 端已可提供实时数据）。
- [todo] 各端首次启动与监听细节统一（见 `docs/runtime.md`）。
