# 约瑟传说 Android 客户端

约瑟传说安卓正式版客户端独立工程（Adobe AIR 51.3 + Android 原生扩展）。

- **应用名称**：`约瑟传说`
- **应用 ID / 包名**：`com.seer2.origin`（APK 包名 `air.com.seer2.origin`）
- **原生扩展 ID**：`com.seer2.origin.native`
- **版本号**：在 `application.xml` 的 `<versionNumber>` 中维护（正式版起号 `1.0.0`）

## 在 IntelliJ IDEA 中构建

1. 用 IntelliJ IDEA 打开本目录。ActionScript 编辑使用 **Flash/Flex** 插件，项目关联 `AIRSDK_51.3.4.3`。
2. 在运行配置下拉列表选择 **Build Android APK**，点 ▶。同一份 Android 原生扩展和两份 SWF 只编译一次，再为 ARM64、ARMv7 分别打包
   CPU 版和 GPU 版。
3. 从 `out/` 选择对应的安装包：

| 架构    | CPU 版                       | GPU 版                           |
|-------|-----------------------------|---------------------------------|
| ARM64 | `Seer2AndroidApp.apk`       | `Seer2AndroidApp-GPU.apk`       |
| ARMv7 | `Seer2AndroidApp-ARMv7.apk` | `Seer2AndroidApp-GPU-ARMv7.apk` |

优先选 CPU 版以保留原版特效；CPU 版卡顿时可试 GPU 版，部分特效的颜色和明暗可能不同。

CPU 版沿用包名 `air.com.seer2.origin`；GPU 版使用 `air.com.seer2.origin.gpu`，桌面名称为「约瑟传说 GPU」。两版可以同时安装，登录记录、设置和缓存分别保存。

命令行构建入口：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

## 本机配置

1. **工具链配置 `toolchain.local.psd1`**（参考 `toolchain.example.psd1`）：包含 `AirSdk`、`AndroidSdk`、`Jdk`，指向 AIR SDK
   51.3.4.3、含 API 36 的 Android SDK、JDK 21。
2. **正式签名配置 `signing.local.psd1`**（参考 `signing.example.psd1`）：指向正式 PKCS12 证书（默认 `signing\seer2-release.p12`）与密码。**请务必妥善离线备份 `signing\seer2-release.p12` 及 `signing.local.psd1`**，丢失后将无法对已安装正式版进行覆盖升级。

## GitHub Actions 自动发布

工作流定义在 `.github/workflows/release-apk.yml`，推送 `v*` 标签（如 `git tag v1.0.0 && git push origin v1.0.0`）或在 Actions 页面手动触发即可自动完成编译、正式签名、APK 校验和 GitHub Release 发布。

每次发版会上传 ARM64 和 ARMv7 各自的 CPU、GPU 安装包，并附上每个 APK 的 SHA-256 校验文件。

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
