# HoundClassTable

跨平台课程表应用。macOS、Windows/Linux、Android 各自用原生技术栈实现，共享同一份 JSONC 课表格式、运行时契约和跨端测试语料。

- 课表是一个可手改的 `schedule.jsonc` 文件，支持注释与尾逗号。
- 支持周次范围、单双周、多套作息、按星期切换作息、连堂与打断型课间。
- 通过 WebDAV 同步，以整个课表文件为同步单元；双端都改过时拒绝自动覆盖。
- 没有账号、没有云端服务，数据留在本地或你自己的 WebDAV。

> 项目仍在早期开发，文件格式和接口可能变化。跨端一致性以 [`shared/fixtures/expected.json`](shared/fixtures/expected.json) 为准。

## 平台状态

| 端 | 技术栈 | 已实现 | 待做 |
| --- | --- | --- | --- |
| macOS | SwiftUI / Swift Package Manager | 课表查看与编辑、菜单栏、周次导航、连堂渲染、`houndctl`、内嵌只读 Web 服务、WebDAV 同步、深浅色外观 | WidgetKit 小组件、App Group、App 图标、公证分发 |
| Windows / Linux | Qt 6 / C++17 | 解析与周次计算 core、`houndctl now/sync`、WebDAV 同步、CTest | GUI 编辑器、Bar、`--kiosk` 大屏模式、内嵌 Web 服务、系统凭据存储 |
| Android | Kotlin / Jetpack Compose | 课表查看与编辑、周次规则、多作息、横屏与阔折叠适配、WebDAV 同步 | Glance 小组件、快速排课、长期文件监听、课表导出 |
| Web | Vite / TypeScript | 只读课表网格、当前课高亮、break 展示 | Qt 端内嵌服务对接 |

## 仓库结构

```
docs/             格式、运行时、API、架构与打包文档
shared/
  fixtures/       跨端测试语料与期望结果
  web/            Vite + TypeScript 只读课表页
mac/              macOS SwiftUI 工程
desktop/          Windows / Linux Qt 6 工程
android/          Android Kotlin 工程
```

## 快速开始

### macOS

要求 macOS 14+、Swift 6。

```bash
cd mac
swift build
swift test
```

打包成 `.app`（先安装 Web 依赖）：

```bash
cd shared/web && npm install
mac/Scripts/package-app.sh
# 输出 mac/dist/HoundClassTable.app
```

打包脚本使用 ad-hoc 签名，适合本机运行；分发给其他 Mac 需要 Developer ID 签名与公证，详见 [`docs/packaging.md`](docs/packaging.md)。

### Windows / Linux（Qt 6）

要求 CMake 3.16+、C++17、Qt 6 的 Core / Widgets / Network 模块。

```bash
cmake -S desktop -B desktop/build -DCMAKE_BUILD_TYPE=Release
cmake --build desktop/build -j
cd desktop/build && ctest --output-on-failure
```

如果 CMake 找不到 Qt，追加 `-DCMAKE_PREFIX_PATH=/path/to/Qt/6.x/<platform>`。

### Android

要求 JDK 17、Android SDK 36，以及可用的 `ANDROID_HOME` 或 `local.properties` 中的 `sdk.dir`。

```bash
cd android
./gradlew :app:assembleDebug
./gradlew :core:test
```

### Web

要求 Node.js 18+。

```bash
cd shared/web
npm install
npm run build
npm test
```

### CLI

macOS 与桌面端都提供 `houndctl`：

```bash
houndctl now [schedule.jsonc] --at 2025-09-01T08:10:00
houndctl sync [schedule.jsonc] --json
```

课表路径按“显式参数 > `HOUNDCLASSTABLE_FILE` > 平台默认路径”解析。WebDAV 密码通过 `HOUNDCLASSTABLE_WEBDAV_PASSWORD` 提供；macOS 优先读取系统钥匙串。

## 文档

- [`docs/architecture.md`](docs/architecture.md)：总体架构、仓库布局与各端实现状态
- [`docs/format.md`](docs/format.md)：`schedule.jsonc` 格式规范（跨端唯一契约）
- [`docs/runtime.md`](docs/runtime.md)：文件位置、监听、写入与 WebDAV 同步
- [`docs/api.md`](docs/api.md)：内嵌只读 HTTP API
- [`docs/packaging.md`](docs/packaging.md)：macOS 打包与分发

## 参与贡献

- 修改格式或语义时，先改 `docs/format.md`，再同步 `shared/fixtures/`；四端内核都必须通过同一批测试语料。
- 项目不做遥测，也不引入账号体系；除 WebDAV 与 `127.0.0.1` 上的只读服务外，不应新增对外网络请求。
- 提交前请运行受影响端的测试。

## 许可证

本项目以 [MIT 许可证](LICENSE) 发布。

桌面端动态链接 Qt 6（LGPL-3.0），Android 与 Web 端使用若干 Apache-2.0 / MIT 组件。发布二进制前请阅读 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)，并保留相应的许可证与版权声明。
