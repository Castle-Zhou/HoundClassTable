# 运行时与存储契约

本文档定义各端如何定位、加载、监听课表文件。`schedule.jsonc` 的内容格式见 `docs/format.md`。

## 文件位置

| 平台 | 默认路径 | 状态 |
|---|---|---|
| macOS | `~/Library/Application Support/HoundClassTable/schedule.jsonc` | 已实现 |
| Windows | `%APPDATA%\HoundClassTable\schedule.jsonc` | [todo] |
| Linux | `$XDG_CONFIG_HOME/houndclasstable/schedule.jsonc`，未设置时为 `~/.config/houndclasstable/schedule.jsonc` | [todo] |
| Android | 应用私有目录 `files/schedule.jsonc` | [todo] |
| Web | 不持有文件，由宿主 App 的内嵌服务提供 | [todo] |

## 路径解析顺序

1. 显式参数（CLI 中的文件路径参数）
2. 环境变量 `HOUNDCLASSTABLE_FILE`
3. 平台默认路径

macOS App 与 `houndctl` 已实现 2、3 两条；CLI 显式参数优先。

## 首次启动

- 父目录不存在时创建。
- 文件不存在时写入内置示例课表（macOS App 使用 target 资源中的 `sample.schedule.jsonc`）。
- 首次启动不引导用户选择文件，默认路径即工作路径。

## 加载与监听

macOS App 已实现：

- 同时监听课表文件本身与所在目录：文件内容写入、原子替换、删除、重命名都会触发重新加载。
- 事件经 150ms 防抖后读取；文件在替换过程中短暂不可读时重试。
- 解析失败时保留上一次有效课表，并在界面显示错误信息。
- 每 30 秒刷新一次当前时间，更新当前课/下一课与自动跟随的周次。
- 文件编码固定为 UTF-8。

其他端 [todo]。

## 写入

macOS App 已实现：

- GUI 保存使用 `Data.write(options: .atomic)` 原子写入，避免监听方读到半截文件。
- 保存前把磁盘当前文本与最近一次加载/保存的文本比较；不一致视为外部修改，要求用户选择覆盖保存或重新加载。
- 有未保存修改时，文件监听不会覆盖内存中的内容，只标记“外部修改”。
- 保存输出规范化 JSONC：固定字段顺序、自动分节注释、省略默认值；手写注释与未知字段不保留。
- 外部编辑（手写 JSONC）与 GUI 保存共用同一文件，不做额外锁。

其他端 [todo]。

## 内嵌 Web 服务

macOS App 已实现（`HoundWeb` 库 + App 层 `WebServiceController`），API 契约见 [`api.md`](api.md)。

- 固定监听 `127.0.0.1:8787`（仅回环），无鉴权、只读。端口被占用时只报错并在菜单栏显示原因，不自动换端口，不影响 App 其他功能。
- 提供 `GET /api/schedule`、`GET /api/now`、`GET /api/health`；其他方法返回 405。
- 每次请求读取当前内存课表，App 内保存或外部改动重载后无需重启服务。
- 静态资源来自 `shared/web` 的构建产物（Vite `dist`），按以下顺序取第一个包含 `index.html` 的目录：
  1. 环境变量 `HOUNDCLASSTABLE_WEB_ROOT`；
  2. App bundle 中的 `web` 资源（为后续打包预留，当前 target 未包含）；
  3. 当前工作目录下的 `shared/web/dist`、`../shared/web/dist`；
  4. 基于源码路径 `#filePath` 上溯到仓库根的 `shared/web/dist`（仅开发期回退）。
- 都找不到时服务仍启动，静态路径返回 404，API 不受影响。
- 菜单栏提供「在浏览器中打开课表」，并显示运行中端口或失败原因。
- App 退出时（`NSApplication.willTerminateNotification`）停止服务并释放端口。

## App Group 与小组件

- macOS 小组件扩展需要读取同一份课表。当前文件位于 Application Support，WidgetKit 扩展在沙箱中无法直接访问。[todo]
- 后续方案：迁移到 App Group 容器，主 App 写入、扩展读取；迁移时保留旧路径的导入逻辑。
