# Kirz FlClash Fork 说明文档（阶段 A + 阶段 B + 代理与连接增强 + Shizuku 保后台 + 聚合配置）

> 本文档记录个人 Fork 分支 `kirz`（基于 `concord-net/FlClash@main`）的基线提交、包名并存、严格签名守卫、更新隔离、脚本锁定与 `customProxyConfigs` 保护机制、单节点入库与落地链式一屏、托管最小补齐（G1 标准分流模板生成器 + G3 自定义配置导出 YAML）、代理页长按三件套/倍率徽章/连接详情 IP 信息卡、Shizuku 标准档后台保活、多订阅聚合配置（直通脚本覆写管线）、CI 工作流以及已知限制。

---

## 1. 基线信息

- **上游仓库**：`https://github.com/concord-net/FlClash.git`
- **上游分支**：`main`
- **基线 Commit**：`3bd22c4`（`perf(site): keep a phone's frames short, stop a flick at each scene and match the app's dashboard`）
- **子模块只读引用（未修改）**：
  - `concord`：`75f4014f32e149732979cf167485820199263400`（`fix(config): apply source permissions once after scripts`）
  - `plugins/prism_ui`：`c661c8040033daac613f12e8bedae0f4d061e69f`（`fix(glass): pack contrast UV and fade within the Metal buffer limit`）
- **应用版本（`pubspec.yaml`）**：`0.9.7+2026110401`
- **CI 工具链锁定**：Flutter `3.50.3` / Rust `1.100.0` / Go `1.27.3` / Android NDK `r28c` / Java `17`
- **目标 Fork 仓库与分支**：`Veylune7/FlClash@kirz`（仓库待创建并推送）

---

## 2. 定制清单（共 84 个文件：37 独占新增 + 47 上游修改）

### 2.1 包名并存、应用名与严格签名守卫

| 文件 | 改动说明 |
| --- | --- |
| `android/app/build.gradle.kts` | `applicationId` 由 `com.follow.clash` 改为 `com.follow.clash.fork`（debug 后缀 `.dev` -> `com.follow.clash.fork.dev`），与原版 FlClash 完全并存；`namespace` 与 `Components.PACKAGE_NAME` 保持 `com.follow.clash` 以兼容 Kotlin 类路径与 MethodChannel 名称；新增环境变量优先签名读取（`KEYSTORE_PATH`/`KEYSTORE_PASSWORD`/`KEY_ALIAS`/`KEY_PASSWORD`）与 `REQUIRE_RELEASE_SIGNING=true` 硬守卫（缺任一凭证或文件直接抛 `GradleException`，绝不回退 debug 签名）。 |
| `android/common/src/main/res/values/strings.xml` | `app_name` 改为 `FlClash Fork`，`service_channel_name` 改为 `FlClash Fork Service`；自动覆盖启动器应用名、磁贴名称、VPN 会话名与 `FilesProvider` 根目录显示名。 |

> **深链 Scheme 并存与冲突风险**：`android/app/src/main/AndroidManifest.xml` 中原有深链 scheme（`clash://`、`clashmeta://`、`flclash://`，host=`install-config`）**刻意保留原样**，确保机场一键导入订阅正常可用。当手机同时安装原版 FlClash、Bettbox 或其他 Clash 客户端时，系统触发深链会弹出应用选择器或默认拉起曾设为默认打开的客户端；可在 Android 系统「默认应用 / 打开链接」中手动切换，或在应用内直接复制订阅链接导入。

### 2.2 应用内更新隔离

| 文件 | 改动说明 |
| --- | --- |
| `lib/common/constant.dart` | `repository` 改为 `String.fromEnvironment('APP_UPDATE_REPOSITORY', defaultValue: 'Veylune7/FlClash')`，将 Releases API、Atom Feed、Latest Redirect、安装包下载链接与关于页仓库链接统一隔离至个人 Fork 仓库（`Veylune7/FlClash` 尚未创建，建仓前手动检查更新会返回 404，绝不会拉取或误装官方 `concord-net/FlClash` 安装包）。 |
| `lib/models/config.dart` 及 `lib/models/generated/config.{g,freezed}.dart` | `AppSettingProps.autoCheckUpdate` 默认值由 `true` 改为 `false`，默认关闭自动检查更新（同步更新生成文件默认值，零代码生成依赖即可一致编译）。 |

### 2.3 脚本锁定与 `customProxyConfigs` 保留保护

针对痛点：**在资源页点击右上角「全部更新」或后台自动更新时，容易把 `concordScript` 里本地粘贴的 `customProxyConfigs` 链式落地配置覆盖丢失**，采用双层防护（零数据库 schema 改动、零 Rust Concord 改动）：

| 模块 | 文件 | 说明 |
| --- | --- | --- |
| **持久化存储** | `lib/common/constant.dart`、`lib/common/preferences.dart`、`lib/providers/script_lock.dart`、`lib/providers/providers.dart` | 复用现有 `SharedPreferences`（键 `locked_script_ids`）持久化锁定脚本 ID 集合；`LockedScriptIdsNotifier` 经 `SerialTaskScheduler` 串行读写，冷启动提供 `ensureLoaded()` 避免与后台更新竞态；删除脚本时自动清理锁定记录。 |
| **批量/自动更新拦截** | `lib/providers/actions/resources.dart` | 在 `updateAll()` 与 `_due()` 两处均 `await ensureLoaded()` 并严格跳过已锁定脚本。 |
| **未锁定脚本更新保留 `customProxyConfigs`** | `lib/common/script_custom_proxies.dart`、`lib/common/common.dart`、`lib/providers/actions/scripts.dart` | 采用 JS 词法感知扫描器（正确跳过单双引号字符串、模板字符串、单/多行注释与正则字面量，并做括号配对校验）：更新未锁定脚本时，若本地脚本含非空 `customProxyConfigs` 块（支持 `const/let/var customProxyConfigs = [...]/{...}` 与对象属性 `customProxyConfigs: [...]/{...}`），而远程脚本不含 `customProxyConfigs` 或仅含空占位（如 `[]`/`{}`），自动合并保留本地块（空占位原地替换值，无块时插在 `main` 之前），并在手动更新完成时弹成功横幅提示；若本地文件损坏或非 UTF-8 则安全降级为纯远程内容不阻断修复。 |
| **简体中文 UI 入口** | `lib/pages/editor.dart`、`lib/views/config/scripts.dart`、`lib/views/resources.dart` | ① 脚本列表（`ScriptsView`）：尾部显示「已锁定」胶囊标签，长按/右键菜单提供「锁定脚本 / 解锁脚本」开关；② 脚本详情/编辑器（`EditorPage`）：顶部操作栏提供一键锁/解锁图标按钮；③ 资源页（`ResourcesView`）：脚本行显示「已锁定」标签并在菜单提供锁/解锁；④ 对已锁定脚本手动点单条同步时二次弹窗确认。 |
| **单元测试** | `test/common/script_custom_proxies_test.dart`、`test/providers/script_lock_test.dart`、`test/widgets/uncovered_views_test.dart` | 覆盖 JS 词法提取/合并全场景、锁定持久化、跳过 `updateAll`/`_due`、未锁定脚本保留 `customProxyConfigs`、删脚本清锁及 `_RecordingScriptsAction.updateScript` 签名适配。 |

### 2.4 单节点入库 + 落地链式一屏（阶段 B，不含 WARP 注册）

在原生自定义配置管线内，补齐单节点快捷入库与一屏完成落地链式绑定（零数据库 schema 改动、零 Rust Concord 改动）：

| 模块 | 文件 | 说明 |
| --- | --- | --- |
| **纯逻辑模型** | `lib/models/single_node_intake.dart` | 支持分享链接与单节点 YAML 自动识别提取；复用 `freeProxyName` 做重名自动编号；复用 `dialerLoopsOf` 做直接/传递环路校验；检测前置代理或策略组 `disable-udp` / 无 UDP 能力并给出警告；生成统一的入库计划（`CustomProxies` + `ProxyGroups` + `ProxyDialers`）。 |
| **一屏录入 UI 与入口** | `lib/views/profiles/custom/single_node_intake.dart`、`lib/views/profiles/custom/custom_proxies.dart`、`lib/views/profiles/custom/custom.dart` | 支持剪贴板粘贴、扫码（复用 `ScanPage`）、导入本地文件、手动输入；节点用途切换「落地节点 / 常规节点」；落地节点在同一屏选定目标自定义配置、前置策略组或节点（自动过滤成环目标并展示 UDP 警告）与加入的策略组；明确提示仅在自定义配置管线内生效（与脚本互斥）。入口挂载于「代理节点库」添加菜单与自定义配置右上角菜单。 |
| **单元测试** | `test/models/single_node_intake_test.dart` | 覆盖分享链接/YAML 提取、重名去重、UDP 警告、直接/传递环路拦截与常规/落地两类保存计划。 |

### 2.5 托管最小补齐 G1 + G3（阶段 B）

| 模块 | 文件 | 说明 |
| --- | --- | --- |
| **G1 一键标准分流模板生成器** | `lib/models/custom_profile_template.dart`、`lib/views/profiles/custom/template_generator.dart`、`lib/views/profiles/custom/custom.dart` | 在自定义配置右上角提供「从标准模板生成」入口：勾选已有普通订阅（自动作为 `proxy-providers` 引用，多订阅可选自动前缀），复用内置 `defaultFilters` 地区正则与广告/流量信息排除正则自动生成地区组与可选自动测速组，按依赖顺序（如 AI / YouTube 优先于 Google）生成常用服务分流组与 MetaCubeX `.mrs` 规则集引用（已有同 URL 规则集自动复用），并可选写入防泄露 DNS 覆写；通过原生 `ProfilesAction.importCustomProfile` 落地，生成后完全可手工二次编辑。 |
| **G3 自定义配置导出 YAML** | `lib/models/custom_profile_export.dart`、`lib/views/profiles/custom/export_yaml.dart`、`lib/views/profiles/custom/custom.dart`、`lib/views/profiles/profiles.dart` | 在自定义配置页标题菜单与配置列表长按/右键菜单提供「导出 YAML / 导出文件」入口：输出完整可移植 YAML（含 `proxies` 及其无环 `dialer-proxy`、`proxy-groups`、`proxy-providers`、`rule-providers`、`dns`/`ntp`/`sniffer`/`tun` 覆写与 `rules`，不含本机绝对路径），经 `encodeYamlTask` 异步编码并用系统文件选择器保存。 |
| **单元测试** | `test/models/custom_profile_template_test.dart`、`test/models/custom_profile_export_test.dart` | 覆盖地区正则复用、策略组/规则依赖顺序、规则集 URL 去重、多订阅前缀、DNS 覆写、远程/本地 provider 导出路径以及成环 `dialer-proxy` 剔除。 |

### 2.6 代理页长按四件套、倍率徽章与连接详情 IP 信息卡（`d238119` + 方案 C 测速）

在代理页卡片与连接详情页补齐节点核验、流式测速与信息展示能力（零数据库 schema 改动；测速通过 `patches/concord/0001-probe-speed-test.patch` 为 Concord 扩展 `probe.speedTest` 流式 RPC）：

| 模块 | 文件 | 说明 |
| --- | --- | --- |
| **独立测速页与代理页长按四件套** | `lib/views/speed_test/{speed_test_page,speed_test_gauge,speed_test_sheets}.dart`、`lib/models/speed_test.dart`、`lib/common/speed_test_store.dart`、`lib/views/tools.dart`、`lib/views/proxies/{card,inspect_sheet,config_info_sheet,purity_sheet,connectivity_sheet}.dart` | 代理页长按四件套（配置信息 / 纯净度检测 / 连通性测试 / 网速测试）+ 工具页「网络测速」独立入口（无副标题），均由 `core.hello` `methods` 能力检测门控。独立测速页采用 FlClash `prism_ui` + 主题色（暖粉适配）+ 超椭圆圆角，功能对齐 Bettbox：速度仪表盘、三阶段步骤条（延迟+抖动 → 下载 → 上传）、2×2 指标卡、实时双轨速率曲线、出站选择器（按规则分流 / 直连 DIRECT / 策略组或节点）、路由规则与服务器展示、三源 Cloudflare（默认，25 MB 分段 Keep-Alive 续下）/ Apple（`mensura` config 动态下载+上传地址）/ Speedtest（自动测延选服 + 手动关键词搜服）、单方向时长 5/10/15/20s（默认 10s）、连接数 1/4/8（默认 4）、14 天本地历史记录；保留我方超越 Bettbox 的高倍率折算提醒（`≥10x` 绝不自动开跑、自动降保险丝至最低档 500 MB 且可手动调高、开测前二次确认）与字节安全保险丝（500 MB / 1 GB / 2 GB，默认 500 MB，覆盖下载+上传总流量）。代理卡长按「网速测试」直接跳转独立测速页并预选该节点。 |
| **节点倍率徽章** | `lib/views/proxies/multiplier_badge.dart`、`lib/views/proxies/card.dart` | 解析节点名称中的倍率标识（支持 `0.1x`、`2X`、`1.5倍`、`倍率:3`、`[0.5]` 等，`0–100` 区间），剥离标题中的重复倍率片段，在卡片右上角按最终两级形态展示。**分档**：`1x` 隐藏不占位；`<10x`（含 `<1x`）为常规档；`≥10x` 为高倍率档。**常规档**：无底色，纯文字 `5x` 样式，`11dp` 常规字重等宽数字，颜色取主题 `colorScheme.onSurface`，浅色 `65%` 不透明度（合成后约 `#696969`，对标签页卡片 `card` 层约 `5.2:1`、列表页卡片 `block` 层约 `5.0:1`），深色 `60%` 不透明度（合成后约 `#A3A3A3`，约 `6.0:1` / `5.4:1`）。**高倍率档**：实心琥珀/深橙超椭圆胶囊（`AppShape.full`，浅色 `#B85408`、深色 `#BD5600`）+ `12dp` 实心 `AppGlyphs.warning` 告警图标 + `11dp` 加粗（`w700`）等宽数字，图标与文字均为白色 `#FFFFFF`，对比度浅色 `4.87:1`、深色 `4.67:1`。**布局**：徽章与 `Expanded` 标题、选中/固定标记同处一行，按实际渲染宽度占位，紧凑、标准、宽松三种卡片都不会与标题重叠；两种形态都在标题首行高度内垂直居中，文字行高收紧为 `1.0`，胶囊内图标与文字居中对齐。读屏文案为「倍率 5x」「高倍率 25x」。 |
| **连接详情 IP 信息卡** | `lib/features/connection/ip_info_lookup.dart`、`lib/features/connection/ip_info_sheet.dart`、`lib/features/connection/tracker_info_detail.dart`、`lib/common/constant.dart`、`lib/common/preferences.dart` | 将连接详情中的「来源 / 目标 / 远程目标」地址行升级为 `IpInfoEntry`，点击弹出 `IpInfoSheet` 展示内核本地 GeoIP / ASN 及复制地址按钮；在线补全（`api.ipquery.io` / `ipwho.is`）由卡片内「在线查询 IP 详情」开关控制且**默认关闭**（`ip_info_online_lookup_enabled`），开启后才对公网 IP 发起在线请求；内网/回环/保留 IP 始终不发在线请求。 |
| **多语言与单元测试** | `arb/intl_*.arb`（7 个）、`lib/l10n/l10n*.dart`（8 个）、`test/features/ip_info_test.dart`、`test/views/multiplier_badge_test.dart`、`test/views/proxy_inspect_test.dart`、`test/views/requests_test.dart` | 同步补齐全部 7 种语言 ARB 键（16 个新键）与生成文件；新增 3 个单测文件覆盖倍率解析与渲染、节点检查弹窗、IP 解析与在线查询，并更新 `requests_test.dart` 适配地址行点击行为。 |

**真机验收要点**：
1. **倍率徽章**：在代理页查看名称含 `0.2x`、`0.5x`、`1x`、`2x`、`5x`、`10x`、`25x` 等倍率的节点，确认标题自动去除多余倍率文本、`1x` 不显示、`<10x` 为无底色灰字、`≥10x` 为带告警图标的实心橙色胶囊、策略组不误显徽章；分别在浅色/深色模式、三种卡片样式以及选中长标题节点时检查对齐与避让。
2. **长按四件套与独立测速页**：长按任一真实代理节点依次点开「配置信息」/「纯净度检测」/「连通性测试」/「网速测试」（直接跳转独立测速页并预选该节点），或从工具页进入「网络测速」（单行标题无副标题）；验证 Cloudflare/Apple/Speedtest 三源及手动搜服、5/10/15/20s 时长、1/4/8 连接、延迟+抖动+下载+上传三阶段仪表盘与曲线、14 天历史记录；验证 `≥10x` 高倍率节点不自动开跑、自动降保险丝至最低档 500 MB 且可手动切换 1 GB / 2 GB、显示折算流量并二次确认。
3. **连接详情 IP 信息卡**：在「连接 / 请求」详情页点击公网目标 IP 确认弹出 IP 信息卡并补全地区/城市/运营商与一键复制；点击 `127.0.0.1` / `192.168.x.x` 等局域网 IP 确认提示「本地或保留地址，不进行在线查询」。

### 2.7 Shizuku 后台保活（标准档）

将 Bettbox Fork 的 Shizuku 标准档保后台完整移植到 FlClash Fork，完全与 VPN 前台服务链路隔离，任何 Shizuku 异常均优雅降级（零数据库 schema 改动、零 Rust Concord 改动）：

| 模块 | 文件 | 说明 |
| --- | --- | --- |
| **Android 依赖与清单** | `android/app/build.gradle.kts`、`android/app/src/main/AndroidManifest.xml`、`android/app/proguard-rules.pro`、`android/app/src/main/kotlin/com/follow/clash/MainActivity.kt` | 开启 `aidl = true` 与 `buildConfig = true`，引入 `dev.rikka.shizuku:api:13.1.5` 与 `dev.rikka.shizuku:provider:13.1.5`；清单显式声明 `rikka.shizuku.ShizukuProvider`（`authorities="${applicationId}.shizuku"`，`INTERACT_ACROSS_USERS_FULL`）；补齐 R8/ProGuard keep 规则；在 `MainActivity` 注册 `ShizukuPlugin`。 |
| **原生保活服务与管理器** | `android/app/src/main/aidl/com/follow/clash/shizuku/IKeepAliveService.aidl`、`android/app/src/main/kotlin/com/follow/clash/shizuku/KeepAliveUserService.kt`、`android/app/src/main/kotlin/com/follow/clash/shizuku/ShizukuKeepAliveManager.kt`、`android/app/src/main/kotlin/com/follow/clash/plugins/ShizukuPlugin.kt` | AIDL 仅暴露无参方法（`queryKeepAliveStatus`/`applyKeepAlive`/`destroy`）；包名严格白名单锁定 `com.follow.clash.fork` / `com.follow.clash.fork.dev`；`ProcessBuilder` 参数数组执行标准四项保活（`deviceidle whitelist`、`RUN_IN_BACKGROUND`、`RUN_ANY_IN_BACKGROUND`、`standby-bucket active`）并逐项回读验证；单次调用后立即 `destroy` + `unbind(remove=true)` 不常驻进程；内置 `shouldShowRequestPermissionRationale()` 永久拒绝引导与 OriginOS/AOSP 系统设置快捷跳转。 |
| **Dart 桥接、开关持久化与 `prism_ui` 页面** | `lib/common/constant.dart`、`lib/common/preferences.dart`、`lib/plugins/shizuku.dart`、`lib/views/config/shizuku_keep_alive.dart`、`lib/views/tools.dart`、`lib/views/config/general.dart` | 复用 `SharedPreferences`（键 `shizuku_keep_alive_enabled`）持久化保活开关；`ShizukuBridge` 走 `MethodChannel('com.follow.clash/shizuku')`；纯 `prism_ui` 页面提供保活开关、四项授权与运行状态回读（Shizuku 运行 / 授权状态 / 保后台服务 / Shizuku 版本）、四项标准保活逐项回读与一键应用、以及系统/OriginOS 防杀补齐入口；在「设置」与「通用 → 启动与后台」两处直接挂载（Android 专属）。 |
| **单元测试** | `test/plugins/shizuku_test.dart` | 覆盖 4 种连接状态与四项授权回读文案、`keepAliveServiceStatusLabel`、4/4 与部分生效报告统计及未知项过滤、降级错误解析以及开关持久化。 |

**真机验收要点**：
1. **清单与运行检测**：安装 Release APK 后打开「工具/设置 → Shizuku 后台保活」（或「通用 → 启动与后台 → Shizuku 后台保活」）；启动 Shizuku/Shizuku-Next 后进入页面，「Shizuku 运行」显示「已运行」、「Shizuku 版本」显示 `v13`（非恒显「未运行」）。
2. **授权与开关**：点击「一键授权 Shizuku」或直接开启「启用 Shizuku 后台保活」开关，通过 Shizuku 弹窗授权后，「授权状态」变为「已授权」，并自动拉起按需 UserService 执行四项标准保活。
3. **四项回读**：确认「保后台服务」显示 `已验证（UID 2000 · 4/4 项生效）`，下方「电池优化白名单 / 允许后台运行 / 允许任意后台运行 / 活跃待机桶」均回读为「已生效」；在 Shizuku 中撤权或停止服务后切回应用，确认页面自动降级提示且 VPN 代理不受影响。
4. **系统保活跳转**：点击「忽略电池优化 / 始终开启 VPN / 允许后台高耗电 / 自启动 / 应用详情」均正常跳转或优雅回退到应用详情并弹横幅提示。

### 2.8 多订阅聚合配置（修正版路线 C MVP，直通覆写脚本管线）

将多个普通订阅的 inline `proxies` 经 Concord 内核规范化读取后展平合并为本地 `ProfileType.file` 配置，直接复用现有 `sourceRecipeOf` → Concord `Source`/`Script`/`Patch`/`Load` 管线与 `ExtendView`（100% 兼容 MyClash 覆写脚本、脚本锁定与 `customProxyConfigs` 链式落地保留；零 Rust Concord 改动、零 Drift schema 升级）：

| 模块 | 文件 | 说明 |
| --- | --- | --- |
| **纯逻辑合并模型** | `lib/models/aggregate_profile.dart` | 每源固定唯一可编辑短标签（订阅默认 `S1`/`S2`、单节点默认 `N1`/`N2`，实时拦截 `.com`/广告词/地区词/倍率正则防误判）；白名单仅取 inline `proxies`（剥离远程 `dns`/`tun`/`inbounds`）并支持直接并入 `AggregateInlineNodeSource` 单节点源；所有节点定义经 `canonicalizeProxyDefinition` 固定键序并去空字段确保稳定序列化；`excludeAdNodes` 同时按原名过滤订阅与单节点；跨源 `dialer-proxy` 采用两阶段解析+全图对称环检测（复用 `dialerLoopsOf`，支持指向订阅最终名与单节点互指，互指成环双方同时剔除链式字段并保留节点本身）；统计跳过的嵌套 `proxy-providers` 并检测源内私有 `dns`/`hosts` 供 UI 告警；`failedSources` 仅记录短标签且日志/错误经 `sanitizeAggregateLogError` 脱敏不打印分享链接与 `definition`；无脚本时自带兜底 `Proxy` 选择组 + `MATCH` 规则；合并为空或任一源读取失败时保留旧文件不覆盖。 |
| **配方存储与备份** | `lib/common/constant.dart`、`lib/common/path.dart`、`lib/database/backup.dart`、`lib/providers/actions/backup.dart` | 当前开发宿主无 Flutter/Dart 工具链，为避免手改 2,000+ 行 `@freezed` 生成文件，配方升级至 `version: 2`（向下兼容 v1；读到 `version > 2` 时拒绝写回并提示升级，不覆盖磁盘），原子存储于 `homeDir/aggregate_profiles.json`（内容不变跳过写盘）并通过 `BackupEntries.aggregateProfiles` 纳入 `.zip` 备份与恢复；删除聚合配置时同步清除配方内单节点凭据（入库时默认不写入本地节点库，若用户手动开启「同时保存到本地节点库」，则节点库副本独立保留）。后续具备 `build_runner` 环境时可平滑迁入 `ProfileOverrides`（`profiles.overrides` JSON 列）。 |
| **响应式协调器与预校验** | `lib/providers/aggregate_profiles.dart`、`lib/providers/providers.dart`、`lib/providers/actions/profiles.dart`、`lib/manager/app_manager.dart` | 经 `core.previewProfile(Recipe(source: path), document: true)` 取内核规范化文档（解 YAML 锚点、保 `short-id` 前导零字符串）；提供 `addInlineNodeToAggregate` 与 `readAggregateDialerCandidates` 支持单节点直接落入聚合与链式前置选择；合并后写临时文件带绑定脚本执行 `previewProfile` 验证通过再原子替换；字节一致跳过写盘与 `touchProfile` 免重载断流；监听 `profilesProvider`（源 `lastUpdateDate` 变更含 `saveContent` / 源删除）与 `coreStatusProvider`（启动核对）经 `SerialTaskScheduler` 防抖串行重建；删源时经 `providerUsers()` 弹窗提醒。 |
| **`prism_ui` 交互与入口** | `lib/views/profiles/aggregate.dart`、`lib/views/profiles/custom/single_node_intake.dart`、`lib/views/profiles/add.dart`、`lib/views/profiles/profiles.dart` | `AddProfileMenu` 新增「聚合配置」与「添加单节点」入口；卡片副标题区分普通本地文件（「聚合 · N 订阅 + M 单节点」/「聚合 · N 个订阅」/「聚合 · M 个单节点」/「聚合 · 来源已缺失」），长按菜单支持编辑聚合源 / 添加单节点 / 同步源订阅 / 扩展（挂 MyClash 脚本）/ 预览 / 导出 / 删除；`SingleNodeIntakeView` 支持直接选目标聚合配置、编辑单节点短标签与选聚合内前置节点（自动过滤成环目标与提示 UDP 风险），保存即并入聚合走同一套覆写脚本；`AggregateProfileView` 增设「已选单节点源」分区支持增删排序与改标签（自动同步前缀前置名，订阅+单节点合计至少保留 1 项）。 |
| **单元测试** | `test/models/aggregate_profile_test.dart` | 覆盖短标签默认生成（`S1`/`N1`）与正则拦截、`short-id` 字符串保留、重名去重、`dialer-proxy` 同源/单节点重映射与无效/成环剔除、UDP 前置告警、纯单节点聚合、私有 DNS/hosts 与嵌套 provider 检出、空合并保护、`inlineNodes` JSON 序列化与备份兼容以及受影响聚合计算。 |

**真机验收要点**：
1. **新建与短标签校验**：点配置页右上角 `+ → 聚合配置`，勾选 2+ 条已有订阅，尝试把短标签改为 `sub.com`、`主力机场`、`HK1`、`2x`、`[1.5]` 确认被拦截提示；使用默认 `S1`/`S2`，快捷选中 MyClash 脚本，点右上角 `✓` 保存并合并。
2. **单节点直接落入聚合与链式落地**：通过配置页 `+ → 添加单节点`、聚合卡片长按菜单「添加单节点」或聚合编辑页「添加单节点源」，粘贴/扫码导入单节点，选择目标「聚合 · xxx」、确认默认短标签 `N1` 及合并后名称预览；选「落地节点（链式）」并挑选聚合内某个订阅节点（如 `S1 香港 01`）为前置（检查 UDP 警告与成环过滤），保存后查看代理页确认节点已并入该聚合且经同一套 MyClash 脚本分流生效；聚合卡片副标题更新为「聚合 · N 订阅 + 1 单节点」。
3. **单节点源管理与增删源刷新**：进入「编辑聚合源」确认「已选单节点源」列出该单节点（标题/标签/类型/前置清晰分行）、支持改短标签与上移/下移/移除（订阅+单节点合计仅剩 1 项时拦截移除）；点击「同步源订阅」确认源订阅更新后聚合配置自动重建并保留单节点源，节点无变化时不触发无意义断流重载；在配置页尝试删除被聚合引用的源订阅确认弹窗列出受影响聚合配置。
4. **告警报告与备份**：若源订阅含私有 DNS/hosts 或嵌套 `proxy-providers`，确认编辑页底部「最近一次合并报告」清晰列出对应告警与节点统计（含「单节点 M」）；执行备份与恢复确认 `aggregate_profiles.json`（含单节点源）一并还原。

### 2.9 GitHub Actions 工作流（4 个独占新增）

- **`.github/workflows/kirz-build-android.yml`**：
  - `push` 到 `kirz` 分支或 `workflow_dispatch` 触发；
  - 检出前将子模块 SSH URL 自动改写为 HTTPS，确保 `concord` 与 `plugins/prism_ui` 子模块正常拉取；
  - **严格签名守卫**：缺少 `KEYSTORE_BASE64`/`KEYSTORE_PASSWORD`/`KEY_ALIAS`/`KEY_PASSWORD` 任一 Secret 直接 `exit 1` 失败，绝不回退 debug 签名；打包后再用 `apksigner verify` 校验非 `CN=Android Debug` 证书；
  - 构建前自动跑 `cargo test`（`concord-proto`、`concord-engine` `probe::speed_test`、`concord-api` `convert::probe`）、`flutter analyze --no-fatal-infos`、全部定制单测（脚本锁定、协议契约、单节点入库、标准分流模板、自定义配置导出、聚合配置、Shizuku 保后台、倍率徽章、节点检查、IP 信息卡）及 FlClash 核心 Lint 单测；
  - 仅构建 Android arm64-v8a Release APK，产物命名 `FlClash-Fork-v<version>-<short_sha>-android-arm64-v8a.apk` 并附 `.sha256`。
- **`.github/workflows/kirz-build-windows.yml`**：
  - `push` 到 `kirz` 分支或 `workflow_dispatch` 触发；运行于 `windows-2022`；
  - 复刻上游 Windows x64 构建链（Rust `1.100.0` `x86_64-pc-windows-msvc` + NASM + LLVM + Go `1.27.3` + Flutter `3.50.3` `channel: master` + CA Bundle SHA256 校验 + `dart tool/package.dart windows --env stable -v`）；
  - 桌面端无 Authenticode 签名不阻塞构建，同时产出版本化安装版 `FlClash-Fork-v<version>-<short_sha>-windows-amd64-setup.exe` 与便携版 `FlClash-Fork-v<version>-<short_sha>-windows-amd64-portable.zip`（均附 `.sha256`）。
- **`.github/workflows/kirz-build-macos.yml`**：
  - `push` 到 `kirz` 分支或 `workflow_dispatch` 触发；运行于 `macos-latest`，矩阵并行构建 `arm64`（Apple Silicon）与 `amd64`（Intel）；
  - 复刻上游 macOS 构建链（Rust `1.100.0` 对应 target + Go `1.27.3` + Flutter `3.50.3` + CA Bundle SHA256 校验；`amd64` 构建前按 `.agents/flutter-upgrade.md` 禁用 `FLTEnableImpeller` 并在清理阶段还原；`dart tool/package.dart macos --arch <arch> --env stable -v` 自动校验 `lipo` 架构并用 `appdmg` 打 `.dmg`，同时以 `ditto` 打包 `.zip`）；
  - 桌面端无 Apple 签名/公证不阻塞构建，产物命名 `FlClash-Fork-v<version>-<short_sha>-macos-<arch>.{dmg,zip}`（均附 `.sha256`），README 已注明右键打开与 `xattr -cr /Applications/FlClash.app`。
- **`.github/workflows/kirz-sync-upstream.yml`**：
  - 每周一 UTC 01:17（北京时间 09:17）定时 + `workflow_dispatch` 触发；
  - 标准三方合并 `concord-net/FlClash@main` 到 `kirz`（严禁 `-X theirs`）；
  - 内置 112 个文件保护清单（`protected_files`，含 `.gitattributes`、`patches/prism_ui/`、`tool/apply_prism_ui_patches.sh` 等）与合并后不变量守卫（`guard_errors`，含 `concord` 与 `plugins/prism_ui` 子模块补丁可应用性检查，以及 `arb/intl_*.arb` 与 `lib/l10n/*.dart` 新增键/getter 校验），冲突、守卫失败或推送被拒时写入 `GITHUB_STEP_SUMMARY` 并在仓库启用 Issues（`has_issues=true`）时创建/更新 Issue。
  - 所有 4 个 `kirz-*.yml` 工作流均已将第三方 Action 锁定至 40 位 commit SHA，Android 签名密码仅注入构建 APK 单步 `env:` 不写入 `GITHUB_ENV`，Windows 检出前强制 `core.autocrlf=false` 并配合 `.gitattributes` 与 `apply_concord_patches.sh` 统一 LF。

---

## 3. 上游同步与冲突处理

1. 默认由 `Kirz Sync Upstream` 每周一自动同步 `concord-net/FlClash@main`。
2. 如收到 `[Upstream Sync Conflict ...]` 或 `[Upstream Sync Guard Failed ...]` Issue，按以下步骤本地手动合并：
   ```bash
   git fetch origin kirz
   git checkout kirz
   git remote add upstream https://github.com/concord-net/FlClash.git 2>/dev/null || true
   git fetch upstream main
   git merge upstream/main
   # 若 arb/intl_*.arb 与 lib/l10n/*.dart 发生冲突：先合并 arb/*.arb 中的新增键，再运行 flutter gen-l10n 重新生成 lib/l10n/*.dart（勿手改生成文件）
   # 解决冲突并核对定制清单与不变量后推送
   git push origin kirz
   ```
3. 后续如有新增定制文件，需同步更新 `.github/workflows/kirz-sync-upstream.yml` 的 `protected_files` 与 `guard_errors`，并更新本文档。

---

## 4. 已知限制与待办事项

- **待建仓与推送**：`Veylune7/FlClash` 仓库尚未在 GitHub 创建，当前所有改动仅保留在本地 `kirz` 分支；建仓并推送前，应用内更新检查不会找到有效 Release。
- **必需 GitHub Secrets**：
  - `KEYSTORE_BASE64`、`KEYSTORE_PASSWORD`、`KEY_ALIAS`、`KEY_PASSWORD`（必填，缺一即终止构建）
  - `SYNC_PAT`（可选，具备 `repo` + `workflow` 权限；配置后可在上游改动 `.github/workflows/**` 时自动推送，并级联触发 Android 构建）
- **本地无 Flutter 工具链**：阶段 A 与阶段 B 均仅做静态编辑、规则校验与脚本自查，未执行本地 `flutter analyze` / `flutter test` / `flutter build`；首次推送 `kirz` 到 GitHub 后，将以 `Kirz Build Android arm64 APK` workflow 的分析、单测与构建日志作为首轮编译验证。
- **单节点入库与落地链式边界**：单节点入库支持直接落入**聚合配置**（作为内联源与订阅合并后共同走同一套覆写脚本）或原生**自定义配置**（`ProxyDialers` + 策略组）；普通单条 URL/本地订阅仍不会自动注入本地节点。
- **G3 导出 YAML 中的本地提供者说明**：当自定义配置引用远程 URL 订阅与远程规则集时，导出的 YAML 完整包含 `type: http` 与原始 `url` 可直接跨设备导入；若引用了纯本地文件订阅或本地规则集，则以相对路径 `./providers/...` / `./ruleset/...` 占位，跨设备导入时需手动补齐对应本地文件或改为远程订阅。
- **上游测试默认值提示**：若将来在公开仓库运行上游全量 `build.yaml`，其中 3 个测试文件（`test/models/config_test.dart`、`test/widgets/update_dialog_test.dart`、`test/widgets/uncovered_views_test.dart`）原断言默认 `autoCheckUpdate == true`，本阶段为最小化上游冲突面未改动上游测试文件，已由专属 `kirz-build-android.yml` 运行相关单测。
- **未触碰区域**：零改动 Drift 数据库 schema（v27）；`concord` 与 `plugins/prism_ui` 子模块 gitlink 均指向各自官方仓库，内核与 UI 框架扩展统一以父仓补丁形式托管于 `patches/concord/` 与 `patches/prism_ui/`。
- **`prism_ui` 子模块补丁维护说明（转场流畅度 + 分组圆角根治）**：
  - 补丁文件：[patches/prism_ui/0001-pop-transition-performance.patch](patches/prism_ui/0001-pop-transition-performance.patch)、[patches/prism_ui/0002-generate-group-row-positions.patch](patches/prism_ui/0002-generate-group-row-positions.patch)，应用脚本：[tool/apply_prism_ui_patches.sh](tool/apply_prism_ui_patches.sh)（CRLF 自动归一化、幂等）。
  - 改动范围（3 个 `prism_ui` 文件）：
    1. `lib/page_transition.dart`：`_updateMotionSnapshot()` 在 `secondary.status == AnimationStatus.reverse && animation.isCompleted && !_touched` 时同样启用底层页快照，返回动画结束或用户触摸底层页后立即恢复实时绘制，避免返回代理页时每帧重绘全部卡片。
    2. `lib/foot_bar.dart`：`FloatingFootBar` 监听 `CardRouteMixin.barItems`，路由动画期间将液态玻璃降级为实心浮层背景，动画结束自动恢复；主仓 [lib/ui/scaffold/scaffold.dart](lib/ui/scaffold/scaffold.dart) 与 [lib/pages/home.dart](lib/pages/home.dart) 对顶栏与底部 `NavigationDock` 采用同机制降级。
    3. `lib/list.dart`：`generateGroup()` 改为只按连续列表行区间分配 `ItemPosition`，跳过 `Padding`/`Column`/`Wrap`/`SegmentedControl` 等非列表行容器，根治测速设置页、Shizuku 页及单节点导入页中卡片「半边方角+多余底部分隔线」问题。
  - 配合测速页优化：[speed_test_page.dart](lib/views/speed_test/speed_test_page.dart) 在路由进入 `AnimationStatus.reverse` 首帧立即取消测速流订阅并停止仪表盘 ticker（无多余 `setState`）；[speed_test_gauge.dart](lib/views/speed_test/speed_test_gauge.dart) 用 `RepaintBoundary` 隔离重绘并用 `GaugeScaleLabelCache` 缓存 9 个刻度的常亮/已过两套 `TextPainter`（零逐帧布局与泄漏）。
  - 三平台 CI 构建 workflow 在 `apply_concord_patches.sh` 后自动执行 `bash tool/apply_prism_ui_patches.sh`；每周 `kirz-sync-upstream.yml` 自动校验补丁可应用性。
- **Concord 内核补丁维护说明（`probe.speedTest` + `probe.speedTestServers`）**：
  - 补丁文件：[patches/concord/0001-probe-speed-test.patch](patches/concord/0001-probe-speed-test.patch)，应用脚本：[tool/apply_concord_patches.sh](tool/apply_concord_patches.sh)（幂等，已应用时自动跳过）。
  - 改动范围（12 个 Concord 文件，核心逻辑集中于新文件 `crates/engine/src/probe/speed_test.rs`，共享文件仅做最小注册与转发）：`crates/engine/src/probe/{speed_test.rs,ctx.rs,mod.rs}`、`crates/engine/src/{lib.rs,engine/views.rs}`、`crates/proto/src/{registry.rs,types/probe.rs}`、`crates/api/src/{watch.rs,convert.rs,convert/probe.rs,control/proxy.rs}`、`schema/api.json`。
  - **协议与安全约束**：
    - `probe.speedTest` 使用 `StreamPolicy::Latest`（`exec: Inline`），三阶段流式执行（延迟+抖动 → 下载 → 零拷贝流式上传 `UploadBody`）；`probe.speedTestServers`（`exec: Concurrent`）支持按关键词检索 Ookla Speedtest 服务器并经指定出站并发测 `/latency.txt` 排序返回。
    - 取消/断流立即触发 `CancelOnDrop(ctx)` 停止所有并发 `http1` 连接驱动；全局单测速（`Claims.speed_test` 新顶旧，发送 `preempted` 终止事件），不占用共享 `Prober.slots` 探测名额；成功收发块时清理瞬时 worker 错误，避免单连接偶发抖动误判整次测速失败。
    - 请求字段：`proxy`（空=按规则分流、`DIRECT`=直连、或节点/策略组名，拒绝 `REJECT`/`REJECT-DROP`/`PASS`）、`provider`（`cloudflare`/`apple`/`speedtest`/`custom`）、`urls`、`serverHost`/`serverName`、`maxBytes`（默认 500 MiB，上限 2 GiB，下载+上传共享保险丝）、`durationMs`（5/10/15/20s，默认 10s）、`connectTimeoutMs`、`stallTimeoutMs`、`streams`（1..=8，默认 4）、`includeUpload`（默认 `true`）；URL 仅允许 `https://` 且禁账密。
    - 事件完整快照：`phase`、`progress`、`bytes`、`totalBytes`、`elapsedMs`、`ttfbMs`、`latencyMs`、`jitterMs`、`instantMbps`、`averageMbps`（去前 25% 爬坡稳态均速）、`peakMbps`、`downloadMbps`、`uploadMbps`、`url`、`server`、`route`、`httpStatus`、`chains`、`done`、`endReason`、`error`；切网（`RouteStamp.epoch` 变化）立即中断并上报 `networkChanged`。
  - **为什么用父仓补丁而非直接改子模块提交**：`concord/` 是指向 `concord-net/concord.git` 的 git submodule，CI（Android / macOS / Windows 三个构建 workflow）均通过 `actions/checkout@v4`（`submodules: recursive`）拉取；父仓托管补丁并在检出后立即执行 `bash tool/apply_concord_patches.sh`，Android CI 额外执行 `cargo test`（`concord-proto`、`concord-engine` `probe::speed_test`、`concord-api` `convert::probe`）与 `contract_test.dart`。
  - **上游同步维护**：每周 `kirz-sync-upstream.yml` 的不变量守卫会同步更新 `concord` 子模块并对上游最新提交试打 `patches/concord/0001-probe-speed-test.patch`，失败自动开 Issue。本地从源码编译前请先执行一次 `bash tool/apply_concord_patches.sh`。
- **聚合配置配方存储迁移备忘**：当前采用 `homeDir/aggregate_profiles.json` + `BackupEntries.aggregateProfiles`（已支持备份/恢复与删配置清理，避免在无 Flutter 工具链环境手改 `@freezed` 生成文件）；后续在具备 `dart run build_runner build` 环境时，可将 `AggregateProfileSpec` 作为可选字段迁入 `ProfileOverrides`（`profiles.overrides` JSON 列）并在首次启动自动迁移旧 JSON。
- **聚合配置私有 DNS 边界（MVP）**：MVP 会检测并提示源订阅含私有 DNS（如山海机场）或 `hosts`，但暂不自动展开；稳健版（V2）可通过 Concord Patch 阶段注入 `proxy-server-nameserver-policy` 或安全内联 `hosts`（保留 TLS SNI）彻底支持。
- **多语言合并高频冲突提示**：`d238119` 改动了 `arb/intl_*.arb`（7 个）与生成文件 `lib/l10n/l10n*.dart`（8 个）；后续同步上游新增文案时容易在文件尾部产生 JSON/生成代码冲突，解决时只需合并 `arb/intl_*.arb` 键值并执行 `flutter gen-l10n`（或 `flutter pub get`）即可自动重生 `lib/l10n/`。
