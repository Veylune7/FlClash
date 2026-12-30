<div align="center">

<img src="assets/images/icon.png" alt="FlClash Fork" width="88">

# FlClash Fork

基于 [concord-net/FlClash](https://github.com/concord-net/FlClash) 维护的个人定制分支（`kirz`）<br>
独立包名与原版并存 · 配置托管、节点核验、脚本保护与 Android 后台保活增强

[![Kirz Build Android](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml/badge.svg?branch=kirz)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml)
[![Kirz Build Windows](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml/badge.svg?branch=kirz)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml)
[![Kirz Build macOS](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml/badge.svg?branch=kirz)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml)
[![Upstream](https://img.shields.io/badge/Upstream-concord--net%2FFlClash-1f6feb?style=flat-square)](https://github.com/concord-net/FlClash)
[![Branch](https://img.shields.io/badge/Branch-kirz-238636?style=flat-square)](https://github.com/Veylune7/FlClash/tree/kirz)
[![License](https://img.shields.io/github/license/Veylune7/FlClash?style=flat-square)](LICENSE)

[与上游差异](#与上游差异) · [下载与安装](#下载与安装) · [同步上游](#同步上游) · [上游关键资源](#上游关键资源) · [致谢与许可](#致谢与许可)

<sub>
  上游文档：<a href="https://github.com/concord-net/FlClash/blob/main/README_zh_CN.md">简体中文</a> ·
  <a href="https://github.com/concord-net/FlClash/blob/main/README.md">English</a> ·
  <a href="KIRZ_FORK_NOTES.md">完整定制技术说明（KIRZ_FORK_NOTES.md）</a>
</sub>

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="snapshots/preview-dark.png">
    <img alt="FlClash 界面预览" src="snapshots/preview.png" width="92%">
  </picture>
</p>

## 项目简介

本仓库（`Veylune7/FlClash`，分支 `kirz`）是基于上游 **[concord-net/FlClash](https://github.com/concord-net/FlClash)** `main` 分支长期跟进的个人定制 Fork，覆盖 **Android（`arm64-v8a`）、Windows（`x64`）与 macOS（`arm64` + `amd64`）** 三平台构建，重点增强配置管理、脚本保护、节点核验与 Android 后台保活体验。

设计原则：**Android 与原版 FlClash 完全并存**、**保持上游 `concord` 子模块指针不变**（内核测速扩展以补丁托管于 `patches/concord/`）、**零改动 Drift 数据库 schema**，尽量缩小与上游的冲突面以便长期每周自动同步。

| 项目 | 上游原版（FlClash） | 本 Fork（FlClash Fork） |
| --- | --- | --- |
| Android 包名 | `com.follow.clash` | `com.follow.clash.fork`（可同机并存） |
| 应用 / 磁贴名称 | `FlClash` | `FlClash Fork`（Android） |
| 更新源仓库 | `concord-net/FlClash` | `Veylune7/FlClash`（更新隔离） |
| 默认自动检查更新 | 开启 | 关闭（避免误提示或误装原版） |
| CI 维护产物 | 全平台（Android / 桌面端） | Android `arm64-v8a` APK（Release 签名）、Windows `x64`（`.exe` / `.zip`）、macOS `arm64` & `amd64`（`.dmg` / `.zip`） |

## 与上游差异

在完整保留上游 Concord 内核、Material You + Apple 式交互（`prism_ui`）、WebDAV 备份等基础能力之上，本分支新增以下定制能力：

### 配置托管与脚本保护

- **多订阅聚合配置**：将多个普通订阅的 inline 节点经内核规范化展平合并为本地配置，直接接入原生 Concord 覆写脚本管线（完整兼容 MyClash 脚本与 `customProxyConfigs`）；支持可编辑源短标签（默认 `S1`/`S2`，内置正则拦截防止与地区/广告/倍率冲突）、重名自动去重、同源 `dialer-proxy` 跟随重映射与无效/成环剔除、私有 DNS/hosts 与嵌套提供者告警，并纳入 `.zip` 备份与恢复。
- **脚本锁定与 `customProxyConfigs` 保留保护**：支持在脚本列表、编辑器顶栏与资源页一键锁定/解锁脚本，跳过「全部更新」与后台自动更新；更新未锁定脚本时，通过 JS 词法扫描器自动合并保留本地非空 `customProxyConfigs` 链式落地配置，防止误覆写丢失。
- **单节点入库 + 落地链式一屏**：在自定义配置与代理节点库支持剪贴板粘贴、扫码、本地文件导入与手动输入（自动识别分享链接或单节点 YAML），一屏完成落地/常规节点入库、重名编号、直接/传递成环拦截、前置代理 UDP 能力提醒及策略组绑定。
- **一键标准分流模板生成器**：在自定义配置中勾选已有订阅，复用内置地区正则与广告/流量排除正则，一键生成地区组、常用服务分流组、MetaCubeX `.mrs` 规则集引用（同 URL 自动复用）及可选防泄露 DNS 覆写，生成后可自由二次编辑。
- **自定义配置导出 YAML**：在自定义配置页与配置列表菜单一键导出完整可移植 YAML（含节点、无环 `dialer-proxy`、策略组、提供者、规则与覆写，不含本机绝对路径）。

### 代理核验与连接洞察

- **代理页长按四件套（配置信息 / 纯净度检测 / 连通性测试 / 测速）**：长按真实代理节点卡片即可唤出：
  - **配置信息**：查看完整节点 YAML，并自动生成可点击复制的分享链接；
  - **纯净度检测**：逐节点直拨出站 IP 探测（不切换当前选中节点），采用非 Cloudflare IPv4 优先源顺序并校验实际出站链，展示来源/地区/ASN、多跳链路与纯净度评分表盘（遵循隐藏 IP 隐私遮罩）；
  - **连通性测试**：4 路并发逐节点直拨检测内置常用服务可用性、地区与延迟；
  - **节点测速**：通过 Concord 流式 RPC `probe.speedTest` 在独立测速页经该节点执行延迟/抖动、下载与流式上传测速（默认开启上传），不切换当前选中节点。测速源可选 Cloudflare（默认）、Apple、Speedtest（Ookla 自动测延选服与手动搜服）；单方向时长可选 5 / 10 / 15 / 20 秒（默认 10 秒）、并发连接 1 / 4 / 8（默认 4），下载+上传共享字节保险丝 500 MB / 1 GB / 2 GB（默认 500 MB）。结果为去掉前 25% 爬坡段的稳态均速，保留 14 天本地历史（最多 100 条），支持随时取消。打开页面不会自动开测；≥10x 高倍率节点自动将保险丝置于最低档 500 MB（可手动调高），显示按倍率折算的流量上限并经二次确认后才开始。
- **节点倍率徽章**：自动解析节点名中的倍率标识（如 `0.1x`、`2X`、`1.5倍`、`倍率:3`、`[0.5]`）并清理标题中冗余倍率文本；`1x` 隐藏不占位，其余倍率按五档色带显示为彩色胶囊徽章，适配浅/深色主题与三种卡片密度。
- **连接详情 IP 信息卡**：在连接/请求详情页点击「来源 / 目标 / 远程目标」地址，弹出 IP 信息卡展示国家/地区、城市、运营商、ASN 及一键复制；内网、回环与保留地址本地判定，不发起在线查询。

### Android 后台保活与并存隔离

- **Shizuku 后台保活（标准档）**：Android 专属，采用独立 MethodChannel 与按需 UserService（用完即毁），完全与 VPN 前台服务主链路隔离，异常优雅降级；支持电池优化白名单、`RUN_IN_BACKGROUND`、`RUN_ANY_IN_BACKGROUND`、活跃待机桶四项标准保活与逐项回读验证，并内置系统/OriginOS 后台防杀设置快捷跳转。入口位于「工具/设置 → Shizuku 后台保活」及「通用 → 启动与后台」。
- **更新隔离与严格 Release 签名**：应用内更新仓库隔离至 `Veylune7/FlClash` 且默认关闭自动检查更新，杜绝误拉取上游官方包；CI 构建强制校验 Release Keystore 并以 `apksigner` 复核证书，绝不静默回退 Debug 签名。

> 更多实现细节、文件保护清单、已知边界与真机验收步骤，请查阅 **[KIRZ_FORK_NOTES.md](KIRZ_FORK_NOTES.md)**。

## 下载与安装

> [!NOTE]
> 在正式版本挂载到 [GitHub Releases](https://github.com/Veylune7/FlClash/releases) 之前，请先从对应平台的 **GitHub Actions 构建产物（Artifacts）** 下载最新包（下载 Actions Artifact 需要登录 GitHub 账号）。后续正式发版后，三平台安装包将同步发布在 **[Veylune7/FlClash Releases](https://github.com/Veylune7/FlClash/releases)**。

| 平台 | 架构 / 形态 | 签名状态 | Actions 构建入口 | 产物命名（均附 `.sha256`） |
| --- | --- | --- | --- | --- |
| **Android** | `arm64-v8a` APK | 严格个人 Release 签名 | [Kirz Build Android arm64 APK](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml) | `FlClash-Fork-v<ver>-<sha>-android-arm64-v8a.apk` |
| **Windows** | `x64`（`amd64`）安装版 + 便携版 | 未签名（无 Authenticode） | [Kirz Build Windows x64](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml) | `FlClash-Fork-v<ver>-<sha>-windows-amd64-setup.exe`<br>`FlClash-Fork-v<ver>-<sha>-windows-amd64-portable.zip` |
| **macOS** | Apple Silicon（`arm64`）+ Intel（`amd64`） | 未签名 / 未公证 | [Kirz Build macOS (arm64 + amd64)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml) | `FlClash-Fork-v<ver>-<sha>-macos-<arch>.dmg`<br>`FlClash-Fork-v<ver>-<sha>-macos-<arch>.zip` |

下载方式：打开上表对应工作流 → 点击 `kirz` 分支最近一次成功（绿色 ✓）的运行记录 → 在页面底部 **Artifacts** 下载并解压，核对 `.sha256` 后安装使用。

### 安装与平台注意事项

- **Android（同机并存与深链）**：
  - 包名为 `com.follow.clash.fork`，可与原版 FlClash（`com.follow.clash`）及其他代理客户端同时安装、互不干扰数据；
  - 保留 `clash://`、`clashmeta://`、`flclash://`（`install-config`）深链以便机场一键导入。如设备安装了多个同类客户端，系统会弹出选择器或拉起默认应用，可在系统「默认应用 / 打开链接」中调整，或直接在应用内粘贴订阅链接导入。
- **Windows（未签名 SmartScreen 与并存说明）**：
  - 桌面构建不要求代码签名证书，首次运行安装程序或便携版时 Windows Defender SmartScreen 可能弹出「已保护你的电脑」，点击 **「更多信息 → 仍要运行」** 即可；
  - 安装版 `.exe` 沿用上游安装目录与应用标识，会与上游原版安装版共用目录；如需与上游原版同机并存，请直接使用便携版 `.zip`。
- **macOS（未签名应用首次打开 / 去隔离命令）**：
  - Apple Silicon（M 系列芯片）请下载 `arm64` 包，Intel Mac 请下载 `amd64` 包（CI 已按上游规避方案为 `amd64` 自动关闭 Impeller）；
  - 由于个人 Fork 未购买 Apple Developer 签名与公证，首次打开 `.dmg` 拖入 `/Applications` 或解压 `.zip` 后，macOS Gatekeeper 可能提示「无法验证开发者」或「已损坏，无法打开」：
    1. **右键打开**：在访达中右键点击 `FlClash.app` → 选择「打开」→ 在弹窗中再次点击「打开」（macOS 15+ 若被拦可在「系统设置 → 隐私与安全性」底部点击「仍要打开」）；
    2. **终端去隔离属性（推荐，提示“已损坏”时必用）**：
       ```bash
       xattr -cr /Applications/FlClash.app
       ```
- **其他平台 / 架构**：如需 Linux（`.deb`/`.rpm`/`AppImage`）、Windows `arm64`、F-Droid 或 Android `armv7`/`amd64` 安装包，请前往 **[上游 FlClash Releases](https://github.com/concord-net/FlClash/releases/latest)**，或参考下方步骤自行构建。

<details>
<summary><strong>从源码构建（Android / Windows / macOS 示例）</strong></summary>

CI 锁定工具链为 [Flutter](https://docs.flutter.dev/get-started/install) `3.50.3`、[Go](https://go.dev/dl/) `1.27.3`、[Rust](https://rustup.rs/) `1.100.0` 与 Android NDK `r28c`（Windows 另需 NASM、LLVM 与 Inno Setup 6；macOS 需 Xcode 与 `appdmg`）。

```bash
git clone --recursive -b kirz https://github.com/Veylune7/FlClash.git
cd FlClash
bash tool/apply_concord_patches.sh
flutter pub get
# Android arm64
dart tool/package.dart android --arch arm64 --env stable
# Windows x64（setup.exe + portable.zip）
dart tool/package.dart windows --env stable
# macOS（arm64 或 amd64）
dart tool/package.dart macos --arch arm64 --env stable
```

安装包输出至 `dist/`。更多构建依赖请参考 [上游构建文档](https://github.com/concord-net/FlClash/blob/main/README_zh_CN.md#%E4%BB%8E%E6%BA%90%E7%A0%81%E6%9E%84%E5%BB%BA)。

</details>

## 同步上游

本分支通过 **[`Kirz Sync Upstream`](.github/workflows/kirz-sync-upstream.yml)** 工作流持续跟进 `concord-net/FlClash@main`：

- **自动同步周期**：每周一 UTC `01:17`（北京时间 `09:17`）定时触发，亦支持在 Actions 手动触发（`workflow_dispatch`）。
- **合并与守卫策略**：采用标准三方合并（严禁 `-X theirs`），并在合并后自动校验全部定制文件保护清单与核心不变量（包名、严格签名、更新隔离、脚本锁定、聚合配置、节点检查、多语言键、Shizuku 保后台等）。
- **冲突与异常处理**：一旦发生合并冲突、不变量守卫失败或无 `workflow` 权限导致推送受阻，工作流会立即中止并自动在本仓库创建/更新通知 Issue。

<details>
<summary><strong>本地手动同步与冲突处理命令</strong></summary>

```bash
git fetch origin kirz
git checkout kirz
git remote add upstream https://github.com/concord-net/FlClash.git 2>/dev/null || true
git fetch upstream main
git merge upstream/main
# 若 arb/intl_*.arb 与 lib/l10n/*.dart 冲突：先合并 arb/*.arb 中的新增键，再运行 flutter gen-l10n 重新生成 lib/l10n/*.dart
git push origin kirz
```

</details>

## 上游关键资源

本 Fork 继承上游 FlClash 的绝大部分基础功能与生态文档，以下关键入口均来自上游项目：

- **上游仓库与下载**：[concord-net/FlClash](https://github.com/concord-net/FlClash) · [官网（中文）](https://concord-net.github.io/FlClash/zh) · [上游 Releases](https://github.com/concord-net/FlClash/releases/latest) · [F-Droid 仓库（原版）](https://chen08209.github.io/FlClash-fdroid-repo/repo?fingerprint=789D6D32668712EF7672F9E58DEEB15FBD6DCEEC5AE7A4371EA72F2AAE8A12FD)
- **文档与变更记录**：[上游 README（中文）](https://github.com/concord-net/FlClash/blob/main/README_zh_CN.md) · [上游 README（English）](https://github.com/concord-net/FlClash/blob/main/README.md) · [更新日志（CHANGELOG.md）](CHANGELOG.md) · [prism_ui 组件库](https://github.com/chen08209/prism_ui)
- **社区频道（上游）**：[Telegram 频道](https://t.me/FlClash)

<details>
<summary><strong>基础用法速览（订阅链接导入 / Android 自动化）</strong></summary>

- **链接导入配置**（支持 `clash://`、`clashmeta://`、`flclash://`）：
  ```text
  clash://install-config?url=<经过 URL 编码的订阅链接>
  ```
- **Android 自动化 Action**（Tasker / MacroDroid / adb，本 Fork 与原版共用 Action 名称，如同时安装原版可在启动 Intent 中显式指定包名 `com.follow.clash.fork`）：
  ```text
  com.follow.clash.action.START
  com.follow.clash.action.STOP
  com.follow.clash.action.TOGGLE
  ```

</details>

> **问题反馈分流**：
> - 本 Fork 定制功能（聚合配置、脚本锁定、单节点入库、倍率徽章、长按四件套、IP 信息卡、Shizuku 保后台等）的问题，请提交至 **[本仓库 Issues](https://github.com/Veylune7/FlClash/issues)**；
> - 属于上游核心或原版通用能力的问题，请先在原版确认并反馈至 **[concord-net/FlClash Issues](https://github.com/concord-net/FlClash/issues)**，避免打扰上游维护者处理 Fork 专属问题。

## 致谢与许可

### 致谢

- 感谢 **[concord-net/FlClash](https://github.com/concord-net/FlClash)**、**[chen08209](https://github.com/chen08209)**、**[prism_ui](https://github.com/chen08209/prism_ui)**、Concord 内核及所有上游贡献者打造的优秀开源客户端；
- 感谢 **[Shizuku](https://github.com/RikkaApps/Shizuku)** 提供的系统级授权接口能力。

### 开源协议

本项目基于 FlClash 衍生开发，严格遵循 **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)** 许可证开源发布。所有衍生修改均在相同 GPL-3.0 协议下完整公开源代码。
