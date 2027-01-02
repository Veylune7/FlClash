<div align="center">

<img src="assets/images/icon.png" alt="FlClash Fork" width="88">

# FlClash Fork

基于 [concord-net/FlClash](https://github.com/concord-net/FlClash)（v0.9.8 架构）维护的个人定制分支（`kirz-098`）<br>
Android 独立包名并存 · 更新隔离与严格签名 · 磁贴配置名 · Shizuku 后台保活 · 五档倍率徽章

[English](README.md) · **简体中文**

[![Kirz Build Android](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml/badge.svg?branch=kirz-098)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml)
[![Kirz Build Windows](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml/badge.svg?branch=kirz-098)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml)
[![Kirz Build macOS](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml/badge.svg?branch=kirz-098)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml)
[![Upstream](https://img.shields.io/badge/Upstream-concord--net%2FFlClash-1f6feb?style=flat-square)](https://github.com/concord-net/FlClash)
[![Branch](https://img.shields.io/badge/Branch-kirz--098-238636?style=flat-square)](https://github.com/Veylune7/FlClash/tree/kirz-098)
[![License](https://img.shields.io/github/license/Veylune7/FlClash?style=flat-square)](LICENSE)

[与上游差异](#与上游差异) · [下载与安装](#下载与安装) · [使用与自动化](#使用与自动化) · [同步上游](#同步上游) · [致谢与许可](#致谢与许可)

<sub>
  上游文档：<a href="https://github.com/concord-net/FlClash/blob/main/README_zh_CN.md">简体中文</a> ·
  <a href="https://github.com/concord-net/FlClash/blob/main/README.md">English</a> ·
  <a href="KIRZ_FORK_NOTES.md">完整定制与移植进度说明（KIRZ_FORK_NOTES.md）</a>
</sub>

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="snapshots/preview-dark.png">
    <img alt="FlClash 界面预览" src="snapshots/preview.png" width="92%">
  </picture>
</p>

## 项目简介

本仓库（`Veylune7/FlClash`，分支 `kirz-098`）是基于上游 **[concord-net/FlClash](https://github.com/concord-net/FlClash)** `v0.9.8-pre.1+2`（基线提交 `7fe521a`）重新切出并分阶段移植的个人定制 Fork（旧版 0.9.7 定制保留在 `kirz` 分支作为回退）。覆盖 **Android（`arm64-v8a`）、Windows（`x64`）与 macOS（`arm64` + `amd64`）** 三平台构建。

| 项目 | 上游原版（FlClash） | 本 Fork（FlClash Fork / `kirz-098`） |
| --- | --- | --- |
| Android 包名 | `com.follow.clash` | `com.follow.clash.fork`（可与原版同机并存） |
| Android 应用名 | `FlClash` | `FlClash Fork` |
| 桌面端并存性 | — | **不并存**：Windows / macOS / Linux 会覆盖原版并共用数据目录（Windows 建议用便携版 `.zip` 隔离） |
| 更新源仓库 | `concord-net/FlClash` | `Veylune7/FlClash`（Rust `services/host` 与 Dart 同步隔离） |
| 默认自动检查更新 | 开启 | 关闭（`services/host` 默认 `autoCheckUpdate = false`） |
| CI 维护产物 | 全平台 | Android `arm64-v8a` Release APK、Windows `x64`（`.exe` / `.zip`）、macOS `arm64` & `amd64`（`.dmg` / `.zip`） |

## 与上游差异

在完整继承上游 0.9.8 的 Concord 内核、独立 Rust 宿主进程 `services/host`、Material You + Apple 式交互（`prism_ui`）、WebDAV 备份与 MCP 支持之上，当前 `kirz-098` 分支的定制进度如下：

### 已移植（Phase 0 + Phase 1，当前可用）

- **Android 并存隔离与严格 Release 签名**：包名隔离为 `com.follow.clash.fork`、应用名 `FlClash Fork`，Manifest 内 Provider / 权限 / 广播 / Action 统一使用 `${applicationId}` 隔离；Gradle 三层签名守卫杜绝缺失凭证时回退 debug 签名，CI 产物经 `apksigner` 强制校验（缺失直接失败）。
- **应用内更新隔离**：`services/host`（`release.rs`）与 `lib/common/constant.dart` 的更新源统一指向 `Veylune7/FlClash`，`services/host` 默认关闭 `autoCheckUpdate`，避免误拉取或提示与本 Fork 签名不兼容的原版安装包。
- **Android 快捷设置磁贴显示当前配置名**：运行状态下磁贴标题直接显示当前配置名（适配新版 `TileLook` 与 `texts.currentProfileName`），暂停、停止、空名称或默认名称回退显示 `FlClash Fork`。
- **Android Shizuku 后台保活（标准档）**：独立按需 `UserService`（用完即毁，不侵入 VPN 主链路），严格锁定包名白名单 `com.follow.clash.fork(.dev)`，支持电池优化白名单、`RUN_IN_BACKGROUND`、`RUN_ANY_IN_BACKGROUND`、活跃待机桶四项设置与逐项回读验证，并提供系统 / OriginOS 后台防杀设置快捷跳转。入口位于「工具 → 设置 → Shizuku 后台保活」及「通用 → 启动与后台」。
- **代理节点五档倍率胶囊徽章**：自动识别节点名中的倍率标识（如 `0.1x`、`2X`、`1.5倍`、`倍率:3`、`×2`、`x0.5`）并清理重复文本；`1x` 及舍入为 `1x` 的值（如 `0.999x`、`1.004x`）不显示徽章也不修改标题；不会误判 `x86` / `x64` / `X1` / `X01` / `X2` / `[1.2]` / `(2.0)` / `[12.25]` / `2倍速`；按五档色带渲染彩色超椭圆胶囊，适配浅/深色模式。
- **三平台 CI 构建与每周上游同步守卫**：适配 0.9.8 Rust 多工作区与 `concord/tool/fetch_ca_bundle.sh`、`CARGO_FLCLASH_SKIP_CORE`；macOS 构建自动校验包内 `FlClashHost.app` 与 `Helpers/flc` 架构切片。

### 待后续阶段移植（Phase 2 ~ Phase 4，当前尚未具备）

> [!NOTE]
> 以下旧 `kirz`（0.9.7）分支的定制功能计划在后续阶段全量移植到 0.9.8 新架构，**当前 `kirz-098` 分支尚未包含**：

- **Phase 2（待移植）**：代理节点长按三件套（配置信息 / 纯净度检测 / 连通性测试）、连接详情 IP 信息卡。
- **Phase 3（待移植）**：独立网速测试页与 Concord 内核测速补丁重基（`patches/concord/0001-probe-speed-test.patch` 当前仅保留于仓库中，未在构建时应用）。
- **Phase 4（待移植）**：脚本锁定（下沉至 Rust `services/host`）与 `customProxyConfigs` 保留保护、多订阅聚合配置、单节点入库与落地链式、G1 一键标准分流模板生成器、G3 自定义配置导出 YAML。

> 完整模块清单、审计修复记录与后续路线见 **[KIRZ_FORK_NOTES.md](KIRZ_FORK_NOTES.md)**。

## 下载与安装

> [!NOTE]
> 正式发版前请先从对应平台的 **GitHub Actions 构建产物（Artifacts）** 下载最新包（下载 Artifact 需登录 GitHub）；后续正式发版后将同步发布在 **[Veylune7/FlClash Releases](https://github.com/Veylune7/FlClash/releases)**。

| 平台 | 架构 / 形态 | 签名状态 | Actions 构建入口 | 产物命名（均附 `.sha256`） |
| --- | --- | --- | --- | --- |
| **Android** | `arm64-v8a` APK | 严格个人 Release 签名 | [Kirz Build Android arm64 APK](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml) | `FlClash-Fork-v<ver>-<sha>-android-arm64-v8a.apk` |
| **Windows** | `x64`（`amd64`）安装版 + 便携版 | 未签名（无 Authenticode） | [Kirz Build Windows x64](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml) | `FlClash-Fork-v<ver>-<sha>-windows-amd64-setup.exe`<br>`FlClash-Fork-v<ver>-<sha>-windows-amd64-portable.zip` |
| **macOS** | Apple Silicon（`arm64`）+ Intel（`amd64`） | 未签名 / 未公证 | [Kirz Build macOS (arm64 + amd64)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml) | `FlClash-Fork-v<ver>-<sha>-macos-<arch>.dmg`<br>`FlClash-Fork-v<ver>-<sha>-macos-<arch>.zip` |

### 安装与平台注意事项

- **Android（同机并存与深链）**：
  - 包名为 `com.follow.clash.fork`，可与原版 FlClash（`com.follow.clash`）同时安装、独立数据目录互不干扰；
  - 保留 `clash://`、`clashmeta://`、`flclash://` 深链以便一键导入订阅或模块；同机安装多个客户端时可在系统「默认应用 / 打开链接」中调整。
- **桌面端（Windows / macOS / Linux）不并存提醒**：
  - **本阶段未对桌面端做包标识、系统服务名与数据目录隔离**，因此桌面端安装版会覆盖原版 FlClash，并与原版共用同一份数据目录；
  - **Windows**：如需与原版隔离使用，请直接下载并解压 **便携版 `.zip`**（数据独立保存在便携目录的 `portable` 文件夹内）。首次运行若触发 SmartScreen 拦截，点击「更多信息 → 仍要运行」；
  - **macOS**：安装会覆盖 `/Applications/FlClash.app` 并共用应用数据目录（建议切换前先备份）。Apple Silicon 选 `arm64`，Intel 选 `amd64`。因未公证，首次拖入 `/Applications` 后请执行：
    ```bash
    xattr -cr /Applications/FlClash.app
    ```
    或在「系统设置 → 隐私与安全性」中点击「仍要打开」；
  - **Linux**：同样会覆盖原版并共用数据目录，建议切换前先备份数据；如需 Linux / Windows `arm64` / F-Droid / Android `armv7` 安装包也可前往 **[上游 Releases](https://github.com/concord-net/FlClash/releases/latest)**。

<details>
<summary><strong>从源码构建（0.9.8 工具链）</strong></summary>

CI 锁定工具链为 [Flutter](https://docs.flutter.dev/get-started/install) `3.50.3`、[Rust](https://rustup.rs/) `1.100.0` 与 Android NDK `r28c`（Windows 另需 NASM、LLVM 与 Inno Setup 6；macOS 需 Xcode 与 Node.js）。当前 Phase 0+1 **不需要**执行 `tool/apply_concord_patches.sh`。

```bash
git clone --recursive -b kirz-098 https://github.com/Veylune7/FlClash.git
cd FlClash
bash concord/tool/fetch_ca_bundle.sh
flutter pub get
# Android arm64
dart tool/package.dart android --arch arm64 --env stable
# Windows x64（setup.exe + portable.zip）
dart tool/package.dart windows --env stable
# macOS（arm64 或 amd64）
dart tool/package.dart macos --arch arm64 --env stable
```

安装包输出至 `dist/`。更多依赖请参考 [上游构建文档](https://github.com/concord-net/FlClash/blob/main/README_zh_CN.md#%E4%BB%8E%E6%BA%90%E7%A0%81%E6%9E%84%E5%BB%BA)。

</details>

## 使用与自动化

- **通过链接导入配置 / 模块**（支持 `clash://`、`clashmeta://`、`flclash://`）：
  ```text
  clash://install-config?url=<经过 URL 编码的订阅链接>
  flclash://install-module?url=<经过 URL 编码的模块地址>
  ```
- **Android 自动化 Action**（Tasker / MacroDroid / adb，因本 Fork 包名为 `com.follow.clash.fork`，Action 前缀已隔离为 `com.follow.clash.fork.action.*`，不会误触发原版）：
  ```text
  com.follow.clash.fork.action.START
  com.follow.clash.fork.action.STOP
  com.follow.clash.fork.action.TOGGLE
  com.follow.clash.fork.action.RESUME
  ```
  通过 adb 触发示例：
  ```bash
  adb shell am start -a com.follow.clash.fork.action.TOGGLE
  ```
- **AI 助手（MCP）**：继承上游 MCP 能力，详见 [MCP_zh_CN.md](MCP_zh_CN.md)。

## 同步上游

本分支通过 **[`Kirz Sync Upstream`](.github/workflows/kirz-sync-upstream.yml)** 工作流定期跟进 `concord-net/FlClash@main`：

- 每周一 UTC `01:17`（北京时间 `09:17`）定时运行，也支持手动触发；
- 采用标准三方合并，合并后校验定制保护文件清单与核心不变量（含 Android 包名、三层签名守卫、Shizuku 声明、`services/host` 更新隔离、磁贴与倍率徽章等）；冲突或守卫失败时中止合并并输出告警。

## 上游关键资源

- **上游仓库与下载**：[concord-net/FlClash](https://github.com/concord-net/FlClash) · [官网（中文）](https://concord-net.github.io/FlClash/zh) · [上游 Releases](https://github.com/concord-net/FlClash/releases/latest)
- **文档与变更记录**：[上游 README（中文）](https://github.com/concord-net/FlClash/blob/main/README_zh_CN.md) · [上游 README（English）](https://github.com/concord-net/FlClash/blob/main/README.md) · [更新日志（CHANGELOG.md）](CHANGELOG.md) · [prism_ui](https://github.com/chen08209/prism_ui)
- **问题反馈分流**：本 Fork 定制相关问题请提交至 **[Veylune7/FlClash Issues](https://github.com/Veylune7/FlClash/issues)**；上游原版通用问题请先在原版复现后反馈至 **[concord-net/FlClash Issues](https://github.com/concord-net/FlClash/issues)**。

## 致谢与许可

- 感谢 **[concord-net/FlClash](https://github.com/concord-net/FlClash)**、**[chen08209](https://github.com/chen08209)**、**[prism_ui](https://github.com/chen08209/prism_ui)**、Concord 内核及所有上游贡献者；
- 感谢 **[Shizuku](https://github.com/RikkaApps/Shizuku)** 提供的系统级授权能力。
- 本项目基于 FlClash 衍生开发，遵循 **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)** 协议开源。
