# Kirz FlClash Fork 说明文档（`kirz-098` · 基于上游 v0.9.8 架构重构移植）

> 本文档记录个人定制分支 `kirz-098`（基于 `concord-net/FlClash@main` v0.9.8 架构）的基线信息、Phase 0 + Phase 1 已完成定制、审计高危修复记录、CI 工作流适配与 Phase 2 ~ Phase 4 全量保留移植计划。旧版 0.9.7 定制完整保留于 `kirz` 分支（`f6ceb5f`）供随时回退与对照移植。

---

## 1. 基线信息

- **上游仓库**：`https://github.com/concord-net/FlClash.git`
- **上游分支与基线 Commit**：`main` @ `7fe521aa`（`v0.9.8-pre.1+2`，`test(views): give the restore tests a downloads directory of their own`）
- **新 Fork 分支**：`kirz-098`（旧 0.9.7 分支 `kirz` @ `f6ceb5f` 保留不删）
- **子模块只读指针（未修改）**：
  - `concord`：`c6d556a108df6e2127832515b945c9c2cc086fa1`
  - `plugins/prism_ui`：`e5ade9163d68d64f653ab2a76811056a7a569370`
- **应用版本（`pubspec.yaml`）**：`0.9.7+2026110401`（随上游 `7fe521aa` 基线）
- **CI 工具链锁定**：Flutter `3.50.3` / Rust `1.100.0`（SHA 锁定 `dtolnay/rust-toolchain@fb72c7dba8678c49f2203198a77b99871dcab9f6`） / Android NDK `r28c` / Java `17`
- **上游 0.9.8 架构变化背景**：持久化、订阅/脚本更新、备份恢复与更新检查已迁入独立 Rust 守护进程 `services/host`；Dart 侧移除 `dio`、`lib/database/backup.dart`、`lib/common/ip_quality.dart`、`lib/plugins/`；Android 侧移除 `ServiceStateMachine.kt`；构建钩子已改用 `CARGO_FLCLASH_SKIP_CORE` / `CARGO_FLCLASH_SKIP_BRIDGE` 与 `plugins/bridge/rust`。

---

## 2. 已完成进度（Phase 0 + Phase 1）

### Phase 0：基线隔离与构建守卫

| 模块 | 涉及文件 | 变更摘要 |
| --- | --- | --- |
| **Android 包名与应用名并存** | `android/app/build.gradle.kts`、`android/common/src/main/res/values/strings.xml`、`test/tool/app_identity_test.dart` | `applicationId` 改为 `com.follow.clash.fork`（debug 后缀 `.dev`），应用名改为 `FlClash Fork`、通知渠道改为 `FlClash Fork Service`。Manifest 中 Provider / 权限 / 广播 / Action 均由 `${applicationId}` 自动隔离；`namespace` 与 MethodChannel 沿用 `com.follow.clash` 以保持两端一致。`app_identity_test.dart` 更新为验证 Fork Android 身份且 Manifest 不含硬编码原版前缀。 |
| **Android 三层严格 Release 签名守卫** | `android/app/build.gradle.kts` | ① `REQUIRE_RELEASE_SIGNING=true` 时配置阶段缺凭证即抛 `GradleException`；② 任意 Release 构建任务（排除 UnitTest/Lint）无签名凭证直接失败；③ Release `buildType` 移除 debug 签名与 `.dev` 后缀回退。密码原样读取不做 `trim()`，避免密码首尾空格被截断。 |
| **更新隔离（Rust + Dart）** | `services/host/src/engine/app_update/release.rs`、`services/host/src/settings/app.rs`、`services/host/src/engine/app_update/tests/mod.rs`、`services/host/tests/{wire/first.json,settings/every.json}`、`lib/common/constant.dart` | 将 `services/host` 硬编码的 `concord-net/FlClash` 改为 `Veylune7/FlClash`（原版 APK 签名不同无法覆盖安装，指向 Fork 仓库既杜绝误拉原版又保留后续发版后手动检查更新能力）；`services/host` 中 `autoCheckUpdate` 默认改为 `false` 并同步更新测试快照与新增 `the_default_source_is_the_forks_own_repository` 单测；Dart `constant.dart` 同步指向 `Veylune7/FlClash`。 |
| **补丁策略与空子模块目录守卫** | `patches/concord/0001-probe-speed-test.patch`、`tool/apply_concord_patches.sh`、`.gitattributes` | 保留 `0001-probe-speed-test.patch` 待 Phase 3 重基，**本阶段任何 workflow 均不应用该补丁**；删除上游已合入的 `concord/0002-upgrade-rquickjs-0.15.patch` 与语义冲突的 `patches/prism_ui/0001`、`0002`。`apply_concord_patches.sh` 改为校验 `[[ -e "${CONCORD_DIR}/.git" ]]`，彻底杜绝未初始化空子模块目录导致 `git apply` 误改父仓。 |
| **4 个 GitHub Actions 工作流升级对齐 0.9.8** | `.github/workflows/kirz-build-{android,windows,macos}.yml`、`.github/workflows/kirz-sync-upstream.yml` | 缓存工作区更新为 `plugins/bridge/rust` + `services/{host,door,cli,tunnel}`（Windows 含 `services/helper`，Android 含 `android/core/jni`）；移除 `yq` 改 `pubspec.yaml` 步骤改用 `CARGO_FLCLASH_SKIP_CORE=1`；CA 证书改用 `bash concord/tool/fetch_ca_bundle.sh`；`dtolnay/rust-toolchain` 锁定 40 位 commit SHA；移除死变量 `APP_UPDATE_REPOSITORY` 与已无需的 Go 安装步骤；Android `keytool` 密码改为 `-storepass:env KEYSTORE_PASSWORD`、`apksigner` 缺失直接 `exit 1`（fail-closed）；macOS 增加包内 `FlClashHost.app` 与 `Helpers/flc` 存在性及 `lipo -archs` 校验；`kirz-sync-upstream.yml` 重写保护清单与不变量守卫（移除已删文件检查，新增 `services/host` 更新隔离与不提前套用补丁检查）。 |

### Phase 1：低冲突功能移植与审计修复

| 模块 | 涉及文件 | 变更摘要与审计修复 |
| --- | --- | --- |
| **Android 快捷设置磁贴配置名** | `android/app/src/main/kotlin/com/follow/clash/TileLabel.kt`、`TileService.kt`、`android/tests/app/TileLabelTest.kt` | 适配 0.9.8 `TileLook`（`RUNNING`/`PAUSED`/`STOPPED`）与 `texts.currentProfileName`，运行中显示配置名，暂停/停止/空/默认名回退应用名；不恢复已删的 `ServiceStateMachine`。 |
| **Shizuku 后台保活（标准档）** | `android/app/build.gradle.kts`、`AndroidManifest.xml`、`proguard-rules.pro`、`MainActivity.kt`、`IKeepAliveService.aidl`、`ShizukuPlugin.kt`、`KeepAliveUserService.kt`、`KeepAliveParsers.kt`、`ShizukuKeepAliveManager.kt`、`android/tests/app/KeepAliveParsersTest.kt`、`lib/common/{constant,preferences,shizuku}.dart`、`lib/views/config/{shizuku_keep_alive,general}.dart`、`lib/views/tools.dart`、`test/common/shizuku_test.dart` | 保留 `ShizukuProvider`（`INTERACT_ACROSS_USERS_FULL`）、包名白名单 `com.follow.clash.fork(.dev)` fail-closed、`ProcessBuilder` 参数数组与 OriginOS 快捷入口；统一路径至 `lib/common/shizuku.dart`；替换上游已删的 `AppGlyphs.verified` 为 `AppGlyphs.checkCircle`。**审计修复**：① `parseAppOp` 先判显式 `Uid mode` / package mode，不再因同行/下文出现 `No operations.` 或 `Default mode: allow` 而将 `ignore`/`deny` 误判为 `allow`；② 命令输出捕获上限放宽至 1 MiB，截断时丢弃尾部半行并上报 `unknown = true`（「未知」）而非假阴性「未在白名单中」；③ 所有 Shizuku Binder IPC（`pingBinder`/`getVersion`/`getUid`/`checkSelfPermission`/`requestPermission`/`bindUserService`/`unbindUserService`/`destroy`/远程调用及 `PackageManager`/`PowerManager` 查询）全部移至 `Dispatchers.IO`；④ 补齐 Kotlin 四项回读解析单测与 Dart `unknown` 状态单测。 |
| **节点五档彩色倍率胶囊徽章** | `lib/views/proxies/multiplier_badge.dart`、`lib/views/proxies/card.dart`、`test/views/multiplier_badge_test.dart` | 嵌入新版 `ProxyCard` 顶栏（`Expanded` + `SelectionBadge` + `ProxyMultiplierBadge`），保留五档配色与深色同色边框。**审计修复**：① 收紧正则（移除无单位 `[N.M]` 规则，ASCII 前缀 `x`/`X` 仅匹配带小数倍率，`倍` 排除 `倍速` 等复合词，禁止整数前导零），`x86`/`x64`/`X1`/`X01`/`X2`/`[1.2]`/`(2.0)`/`[12.25]`/`2倍速` 不再误判或剥字；② 未显示徽章时不剥离节点名；③ `isStandard` 直接与 `label == '1x'` 对齐，`0.999` / `1.004` 不再画出带色 `1x`；④ 修复 `==` 与 `hashCode` 等价关系违约并安全处理 `NaN`/`Infinity`；⑤ 测试移除自证断言并补齐误杀与边界用例。 |
| **文档刷新** | `README_zh_CN.md`、`README.md`、`KIRZ_FORK_NOTES.md` | 中英文 README 按实际已移植功能准确列示并标注 Phase 2 ~ 4 待办；修正 Android 自动化 Action 为 `com.follow.clash.fork.action.*`；明示桌面端（Windows / macOS / Linux）当前不与原版并存并建议 Windows 使用便携版隔离。 |

> **多语言说明**：Phase 0+1 功能文案暂保持硬编码中文（与旧 Fork 一致），未改动上游新增的 ARB 键与生成的 `lib/l10n/` 文件，以保持最低合并冲突面。

---

## 3. 待办路线（Phase 2 ~ Phase 4 · 全量保留）

旧 `kirz`（`f6ceb5f`）中的全部其余定制将按以下阶段完整迁移至 0.9.8 新架构（不做功能精简）：

### Phase 2：节点核验与连接洞察

- **代理页长按三件套**：
  - 配置信息弹窗（完整节点 YAML + 自动生成可复制分享链接）；
  - 纯净度检测弹窗（逐节点直拨出站探测、非 Cloudflare IPv4 优先、多跳链路与评分表盘，适配 0.9.8 移除 `dio` 与 `lib/common/ip_quality.dart` 后的网络层）；
  - 连通性测试弹窗（4 路并发直拨常用服务可用性、地区与延迟）。
- **连接详情 IP 信息卡**：来源 / 目标 / 远程目标点击弹出 GeoIP / ASN 与可选在线查询开关（默认关闭，内网/保留地址本地拦截），适配 0.9.8 无 `dio` 网络调用。

### Phase 3：独立网速测试页与 Concord 内核补丁重基

- 将仓库中保留的 `patches/concord/0001-probe-speed-test.patch` 重基至 0.9.8 的 `concord` 子模块（`c6d556a1` 及后续提交），恢复 `probe.speedTest` / `probe.speedTestServers` 流式 RPC、`schema/api.json` 与 `contract_test.dart`；
- 在三个构建 workflow 与 `kirz-sync-upstream.yml` 中恢复 `bash tool/apply_concord_patches.sh` 及 `concord` 测速单测；
- 移植独立网速测试页（仪表盘、三阶段步骤条、双轨速率曲线、Cloudflare / Apple / Speedtest 三源、字节安全保险丝与 ≥10x 高倍率二次确认、14 天本地历史）及代理卡/工具页入口。

### Phase 4：配置托管与脚本保护（对接 `services/host`）

- **脚本锁定下沉 Rust `services/host` + `customProxyConfigs` 保留保护**：由于 0.9.8 已将订阅与脚本更新迁入 `services/host`，脚本锁定状态与批量/自动更新跳过逻辑需在 `services/host` 实现，并保留未锁定脚本更新时的 JS `customProxyConfigs` 合并保护与 UI 入口；
- **多订阅聚合配置**：对接 0.9.8 `services/host` 的存储、备份恢复与配置重载管线，完整保留多订阅源 + 单节点源展平合并、短标签校验、跨源 `dialer-proxy` 重映射与成环检测；
- **单节点入库与落地链式一屏**：完整保留分享链接/YAML 自动识别、重名编号、成环拦截、UDP 提醒以及落入聚合/自定义配置能力；
- **G1 一键标准分流模板生成器**：勾选订阅复用地区/广告正则，一键生成地区组、常用服务分流组、MetaCubeX `.mrs` 规则集与可选防泄露 DNS 覆写；
- **G3 自定义配置导出 YAML**：自定义配置页与列表菜单一键导出可移植完整 YAML。

---

## 4. 已知边界与待验证项

- **必需 GitHub Secrets**：Android 构建需要 `KEYSTORE_BASE64`、`KEYSTORE_PASSWORD`、`KEY_ALIAS`、`KEY_PASSWORD`（缺一即终止）；`SYNC_PAT`（可选，具备 `repo` + `workflow` 权限）用于上游改动 workflow 时自动推送。
- **桌面端并存边界**：本阶段未改动 Windows / macOS / Linux 的 `app_id`、后台服务名或数据目录，桌面端与原版 FlClash 不并存；Windows 请使用便携版 `.zip` 隔离。
- **CI 与真机验收待在推送后补跑**：
  - GitHub Actions 三平台构建（Android `arm64-v8a`、Windows `x64`、macOS `arm64` + `amd64`）；
  - Android 真机：与原版同机并存安装、固定签名覆盖安装、快捷设置磁贴配置名、Shizuku 授权与四项回读（含 OriginOS 快捷跳转）、倍率胶囊徽章浅/深色渲染；
  - 0.9.7 Fork（`kirz`）升级到 0.9.8 Fork（`kirz-098`）的数据迁移验证。
