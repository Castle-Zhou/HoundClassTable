# 第三方组件与许可证

本项目以 [MIT 许可证](LICENSE) 发布。构建或分发时使用/链接了以下第三方组件；发布二进制时请保留相应声明。本文件不是法律意见，发布前请按实际依赖版本核对。

## 运行时依赖

| 组件 | 使用位置 | 许可证 | 说明 |
| --- | --- | --- | --- |
| Qt 6（Core / Widgets / Network） | `desktop/` | LGPL-3.0，或 GPL-3.0 / 商业许可 | 本项目按 LGPL-3.0 **动态链接**使用。分发二进制时需附 LGPL-3.0 与 GPL-3.0 文本、Qt 版权声明，并保证用户能够替换 Qt 库。动态链接本身满足重新链接要求；若改为静态链接，需随包提供可重新链接的目标文件。Qt 源码：<https://code.qt.io/>；合规说明：<https://www.qt.io/licensing/open-source-lgpl-obligations> |
| AndroidX / Jetpack Compose | `android/app` | Apache-2.0 | 包括 Compose UI、Material 3、Activity、Lifecycle 等 |
| Kotlin 标准库 | `android/` | Apache-2.0 | |
| kotlinx.serialization | `android/core` | Apache-2.0 | JSONC 解析 |
| OkHttp | `android/core` | Apache-2.0 | WebDAV 客户端 |
| Gradle Wrapper | `android/gradle/wrapper` | Apache-2.0 | 仅构建工具 |

## Web 依赖

| 组件 | 许可证 | 说明 |
| --- | --- | --- |
| Vite | MIT | 构建与开发服务器 |
| Vitest | MIT | 测试 |
| TypeScript | Apache-2.0 | |
| esbuild / Rollup / PostCSS 等 Vite 传递依赖 | MIT | 以各包内 `LICENSE` 为准 |

## 测试与构建工具（不随产品分发）

| 组件 | 许可证 |
| --- | --- |
| JUnit 5 | EPL-2.0 |
| CMake | BSD-3-Clause |
| Swift Package Manager | Apache-2.0 |

## 系统框架

macOS 端使用 SwiftUI、WidgetKit、Network.framework 等 Apple 系统框架，不随本项目分发。

## 资源文件

当前仓库未包含第三方字体或图标资源。若后续引入，请在此处补充来源与许可证，并把许可证文本放进安装包或“关于”页面。
