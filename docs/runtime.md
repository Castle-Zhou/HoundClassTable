# 运行时与存储契约

本文档定义各端如何定位、加载、监听课表文件。`schedule.jsonc` 的内容格式见 `docs/format.md`。

## 文件位置

| 平台 | 默认路径 | 状态 |
|---|---|---|
| macOS | 课表库 `~/Library/Application Support/HoundClassTable/`，课表在 `schedules/*.jsonc` | 已实现 |
| Windows | `%APPDATA%\HoundClassTable\schedule.jsonc` | 已实现 |
| Linux | `$XDG_CONFIG_HOME/houndclasstable/schedule.jsonc`，未设置时为 `~/.config/houndclasstable/schedule.jsonc` | 已实现 |
| Android | 应用私有目录课表库，课表在 `files/schedules/*.jsonc` | 已实现 |
| Web | 不持有文件，由宿主 App 的内嵌服务提供 | 不适用 |

## 路径解析顺序

1. 显式参数（CLI 中的文件路径参数）
2. 环境变量 `HOUNDCLASSTABLE_FILE`
3. 平台默认路径

macOS 的 `houndctl` 省略显式路径时解析到课表库中当前选中的课表；桌面端 `houndctl` 沿用旧默认路径。

## 多课表

macOS App 与 Android App 使用统一的本地课表库，所有课表地位相同：

- 每份课表就是 `schedules/` 下的一个独立 `.jsonc` 文件；导入前按 `format.md` 校验，重名时追加序号。
- 每份课表的同步配置放在 `sync/<课表文件名>`；默认远端路径为 `/HoundClassTable/<课表文件名>`，保存设置时会检查同一服务器上的远端路径是否已被其他课表占用。
- 当前选中的课表记录在库根目录的 `active-schedule.txt`（只存文件名）；记录缺失或失效时使用列表第一份。删除当前课表后回退到剩余课表的第一份，至少保留一份课表。
- 界面支持新建空白课表、复制、重命名显示名（改 `meta.name`，不改文件名）、导入、切换、导出为 `.jsonc` 文件以及删除课表；删除已配置同步的课表时询问是否同时删除云端文件。
- 旧布局（根目录 `schedule.jsonc`、`sync.jsonc`，以及带 `schedules/` 前缀的选中记录）在应用启动时自动迁移到 `schedules/` 与 `sync/`。

## 首次启动

- 父目录不存在时创建。
- 课表库为空时写入示例课表：macOS App 使用 target 资源中的 `sample.schedule.jsonc`，Android App 复制 `assets/schedule.jsonc`，保存为 `schedules/schedule.jsonc`；Desktop 数据层提供 `ensureExists`，占位 GUI 尚未调用。
- 首次启动不引导用户选择文件，默认路径即工作路径。

## 加载与监听

所有端共同遵守：

- 文件编码固定为 UTF-8。
- 解析失败时保留上一次有效课表，并记录错误；下一次成功读取后清空错误。
- 有未保存修改时，外部文件变化不覆盖内存内容，只标记“外部修改”。

各端实现：

- macOS App：同时监听课表文件本身与所在目录，文件写入、原子替换、删除、重命名都会触发重新加载；事件经 150ms 防抖，替换过程中短暂不可读时重试；每 30 秒刷新当前课/下一课。
- Desktop：路径解析与原子写入在 `desktop/core`；GUI 仍是占位实现，尚未接入长期文件监听。
- Android：由 App 层在启动与回到前台时读取文件；暂不提供长期文件监听，WebDAV 下载后显式重新加载。

## 写入

所有端共同遵守：

- 使用“同目录临时文件 + 原子替换”保存，避免监听方读到半截文件。
- 保存输出规范化 JSONC：固定字段顺序、自动分节注释、省略默认值；手写注释与未知字段不保留。
- 外部编辑（手写 JSONC）与 GUI 保存共用同一文件，不做额外锁。

各端实现：

- macOS App：`Data.write(options: .atomic)`；保存前把磁盘当前文本与最近一次加载/保存的文本比较，不一致视为外部修改，要求用户选择覆盖保存或重新加载。
- Desktop：`QSaveFile` 提交，路径与文件封装在 `desktop/core/schedule_file`。
- Android：写入同目录临时文件后 `Files.move(..., ATOMIC_MOVE)`；封装在 `android/core` 的 `ScheduleFileStore`。

## WebDAV 同步

同步单元就是当前课表文件本身，不做字段级合并。每份课表可以独立配置同步。各端使用相同的算法与配置字段，实现可以独立。

### 本地配置

每份课表有独立的同步配置文件 `sync/<课表文件名>`，不参与同步：

```jsonc
{
  // WebDAV 服务器根地址，可带路径前缀
  "server": "https://example.com/dav",
  "username": "user",
  // 相对 server 的文件路径，允许包含多级目录；默认按课表文件名生成
  "remotePath": "/HoundClassTable/我的课表.jsonc",
  // 保存成功后自动上传
  "autoSync": true,
  // 上次成功同步时的本地内容 SHA-256；缺失表示尚未建立基线
  "lastSyncedHash": "..."
}
```

路径解析顺序：显式参数 > 环境变量 `HOUNDCLASSTABLE_SYNC_FILE` > 课表库的 `sync/<课表文件名>`（独立文件路径仍沿用同目录 `sync.jsonc`）。

密码不写入配置文件：

- macOS：系统钥匙串，服务名 `com.houndclasstable.app.webdav`，账户为 `<server>|<username>`。
- Android：Android Keystore 加密后保存在应用私有偏好中。
- Desktop / CLI：环境变量 `HOUNDCLASSTABLE_WEBDAV_PASSWORD`；桌面 GUI 后续接入系统凭据存储。

### 远端布局

- 只同步一个文件；目录不存在时按 `remotePath` 逐级 `MKCOL`。
- 使用 HTTP Basic 认证，请求带 `User-Agent: HoundClassTable/<version>`。
- 上传使用 `PUT`，下载使用 `GET`；删除课表时可选同时删除 `remotePath`（`DELETE`，远端不存在视为成功）；不依赖服务器是否返回 ETag。

### 冲突算法

一次同步先读取本地文本与远端文本，分别计算 SHA-256（UTF-8 字节）。`lastSyncedHash` 是上次成功同步后文件的哈希。

| 远端 | 基线 | 本地 == 远端 | 动作 |
|---|---|---|---|
| 不存在 | 任意 | — | 上传 |
| 存在 | 无 | 是 | 无操作，建立基线 |
| 存在 | 无 | 否 | 冲突 |
| 存在 | 有 | — | 按下面两行继续判断 |
| 存在 | 有 | 本地 = 基线、远端 = 基线 | 无操作 |
| 存在 | 有 | 本地 ≠ 基线、远端 = 基线 | 上传 |
| 存在 | 有 | 本地 = 基线、远端 ≠ 基线 | 下载 |
| 存在 | 有 | 两边都 ≠ 基线且本地 == 远端 | 无操作，更新基线 |
| 存在 | 有 | 两边都 ≠ 基线且本地 ≠ 远端 | 冲突 |

冲突时不写本地也不写远端，由用户明确选择“上传本地”或“下载远端”。强制上传/下载跳过冲突判断。

下载前必须先用 `format.md` 的规则解析远端文本；解析失败视为同步失败，保留本地文件不变。上传成功与下载成功后都把对应内容的哈希写回 `lastSyncedHash`。

### 重试

网络错误、HTTP 408/429 与 5xx 最多重试 3 次，间隔 300ms、900ms；4xx（除 408/429）与解析/冲突错误不重试。`PUT` 与 `MKCOL` 是幂等的，可以安全重试。

### CLI

macOS 与 Desktop 的 `houndctl` 都提供：

```bash
houndctl sync [schedule.jsonc] [--settings <sync.jsonc>] \
  [--upload|--download] [--json]
```

- 省略课表路径时按 `HOUNDCLASSTABLE_FILE` > 平台默认路径解析。
- 密码取 `HOUNDCLASSTABLE_WEBDAV_PASSWORD`（macOS 优先取系统钥匙串）。
- 冲突时命令以非零状态退出；`--upload` / `--download` 明确选择方向。
- `--json` 输出 `{ "outcome": "...", "hash": "..." }`。

### 触发时机

- 菜单栏“立即同步”或 CLI `houndctl sync`。
- 保存成功后，如果开启 `autoSync` 且已配置，自动上传；若此时远端也已变化，进入冲突状态，不覆盖任何一边。
- 同步进行中不重复启动同一次同步。下载完成后 App 重新加载课表，并清空“外部修改”提示。

## 内嵌 Web 服务

macOS App 已实现（`HoundWeb` 库 + App 层 `WebServiceController`），API 契约见 [`api.md`](api.md)。

- 固定监听 `127.0.0.1:8787`（仅回环），无鉴权、只读。端口被占用时只报错并在菜单栏显示原因，不自动换端口，不影响 App 其他功能。
- 提供 `GET /api/schedules`、`GET /api/schedule`、`GET /api/now`、`GET /api/health`；其他方法返回 405。只读页面可通过课表列表只读切换查看本地其他课表。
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
