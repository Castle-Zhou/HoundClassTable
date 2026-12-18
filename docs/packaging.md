# macOS 打包

## 生成 .app

```bash
mac/Scripts/package-app.sh
```

输出：

```
mac/dist/HoundClassTable.app
```

脚本会：

1. 构建 `shared/web` 的静态资源；
2. 执行 `swift build -c release`；
3. 组装 `.app`：
   - `Contents/MacOS/HoundClassTable`
   - `Contents/MacOS/houndctl`
   - `Contents/Resources/HoundClassTable_HoundClassTable.bundle`（示例课表等 SPM 资源）
   - `Contents/Resources/web`（Web UI 构建产物）
   - `Contents/Resources/AppIcon.icns`（应用图标，源文件见 `shared/icon/icon.svg`）
   - `Contents/Info.plist`
4. 使用 ad-hoc 签名并校验。

可通过环境变量覆盖版本与 bundle id：

```bash
VERSION=0.2.0 BUNDLE_ID=com.example.houndclasstable mac/Scripts/package-app.sh
```

## 签名与分发

当前使用 `codesign --sign -` 的 ad-hoc 签名：

- 本机可以直接 `open mac/dist/HoundClassTable.app` 运行。
- `codesign --verify` 可以通过。
- `spctl` 会拒绝，因为既没有 Developer ID 签名，也没有公证（notarization）。

因此这个包适合本机使用，不适合直接分发给其他 Mac。要分发需要：

1. Apple Developer 团队与 Developer ID Application 证书；
2. `codesign --options runtime` 签名；
3. `notarytool` 提交公证并 stapling。

这些在拿到开发团队之前无法完成。

## 运行形态

- `LSUIElement = true`：不显示 Dock 图标，仅菜单栏状态项。
- 主窗口按需从菜单栏打开。
- 内嵌 Web 服务监听 `127.0.0.1:8787`，静态资源来自 `Contents/Resources/web`。
- 课表文件仍默认位于 `~/Library/Application Support/HoundClassTable/schedule.jsonc`，不随 App bundle 移动。
- 当前 `Info.plist` 设置了 `NSAllowsArbitraryLoads`，允许自建 WebDAV 使用明文 HTTP；这只是自用测试的取舍，改用 HTTPS 后应移除。

## 当前限制

- 未做公证；其他机器首次打开会被 Gatekeeper 拦截。
