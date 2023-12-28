# 约瑟传说 Android 客户端 (`Seer2AndroidApp`)

约瑟传说安卓正式版客户端独立工程（Adobe AIR 51.3 + Android 原生扩展）。

- **应用名称**：`约瑟传说`
- **应用 ID / 包名**：`com.seer2.origin`（APK 包名 `air.com.seer2.origin`）
- **原生扩展 ID**：`com.seer2.origin.native`
- **版本号**：在 `application.xml` 的 `<versionNumber>` 中维护（正式版起号 `1.0.0`）

## 在 IntelliJ IDEA 中构建

1. 用 IntelliJ IDEA 打开本目录。ActionScript 编辑使用 **Flash/Flex** 插件，项目关联 `AIRSDK_51.3.4.2`。
2. 在运行配置下拉列表选择 **Build Android APK**，点 ▶。该配置使用 **Shell Script** 插件调用 `build.ps1`，依次构建原生扩展、两份 SWF 和正式签名 ARM64 APK。
3. 成品在 **`out/Seer2AndroidApp.apk`**。`out/` 中的文件均可重新生成。

命令行构建入口：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

## 本机配置与发布签名（均不入库）

1. **工具链配置 `toolchain.local.psd1`**（参考 `toolchain.example.psd1`）：包含 `AirSdk`、`AndroidSdk`、`Jdk`，指向 AIR SDK 51.3.4.2、含 API 36 的 Android SDK、JDK 21。
2. **正式签名配置 `signing.local.psd1`**（参考 `signing.example.psd1`）：指向正式 PKCS12 证书（默认 `signing\seer2-release.p12`）与密码。**请务必妥善离线备份 `signing\seer2-release.p12` 及 `signing.local.psd1`**，丢失后将无法对已安装正式版进行覆盖升级。

## GitHub Actions 自动发布

工作流定义在 `.github/workflows/release-apk.yml`，推送 `v*` 标签（如 `git tag v1.0.0 && git push origin v1.0.0`）或在 Actions 页面手动触发即可自动完成编译、正式签名、APK 校验和 GitHub Release 发布。

在仓库 **Settings → Secrets and variables → Actions** 中配置以下 Secrets：

| Secret | 必填 | 说明 |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | 发版必填 | `signing/seer2-release.p12` 的 Base64 编码 |
| `ANDROID_KEYSTORE_PASSWORD` | 发版必填 | 签名证书密码（见本地 `signing.local.psd1`） |
| `FB_URL` / `FB_TOKEN`（或 `FB_USERNAME` + `FB_PASSWORD`） | 可选 | 配置后发版时自动更新改服 `/config/android-release.json` |

## 目录结构

| 目录 | 内容 |
| --- | --- |
| `src/` | AIR 启动器、全局设置浮层、原生扩展桥接（`NativeBridge`） |
| `login/src/` | 登录模块与快速启动源码 |
| `native/` | Android 原生扩展（`com.seer2.origin`：显示适配、磁盘缓存代理、独立进程重启） |
| `assets/` | 封面、登录界面资源、服务器配置与 DNS 查询域名（`launcher.json`） |
| `lib/` | 编译所需的 SWC 库 |
| `signing/` | 正式版签名证书目录（已加入 `.gitignore`） |
| `out/` | 构建产物与最终 APK |

资源服务器地址由 `assets/launcher.json` 中的域名通过 DoH 查询 TXT 记录获取；`android-release.example.json` 是服务端版本公告文件示例，不随 APK 打包。
