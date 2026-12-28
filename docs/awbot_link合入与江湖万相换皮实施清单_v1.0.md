# awbot_link 合入与江湖万相换皮实施清单 v1.0

> 日期：2026-12-27
> 仓库：`/srv/jhwx-app`（独立 AGPL-3.0 仓；基线 commit `c642005` = 上游 `dsh-go@9a2c6fe` 原样全量导入）
> 关联文档：`UPSTREAM_SOURCE.md`（上游指纹与许可防火墙）
> 状态：**方案与接口侦察已完成，代码未动工**（本文所有外部接口、行号、字段与 l10n 规则均已对两棵树实测核对）

---

## 〇、老板决策与硬约束

1. **手机 App 路线**：fork 上游 `dsh-go`（AGPL-3.0）作为底座，合入 `awbot-app` 中的平台连接模块（`awbot_link`），换成「江湖万相」品牌，**在本仓以 AGPL-3.0 开源发布**。服务端（`/srv/aiworkin`）继续走 **100% 自研闭源协议兼容** 路线。
2. **截图不要删**：`app/test` 下 **1,072 张 `.png` golden 截图一张不删、不移出仓库、不加 `.gitignore` 排除**。参考副本 `/srv/jhwx-app-upstream-ref/awbot-app` 的 1,007 张 `.png` 同样一张不删。
   - 换皮后若改动主题色/字标导致 golden 像素基线不一致，**默认保留原 golden 文件不动**，一期验收以「非 golden 测试全绿 + 真机/浏览器人工视觉验收」为准；任何 `--update-goldens` 覆盖基线操作**必须另行向老板请示获批后单独执行**，绝不擅自覆盖或删图。
3. **本仓只做 App**：不在 `/srv/aiworkin` 内写 App 代码，不把 AGPL 代码带进闭源服务端仓；未经老板批准不 `git push`、不对外发布、不打签名正式包对外分发。
4. **Scope 划界（本次一期只做 Scope A）**：
   - **Scope A（本期合入）**：手机 ⇄ 平台服务端（`aijhwx.com`）云端通道——站点地址配置、扫码/手输配对码换 `awb_` 设备令牌、设备令牌安全存储、心跳与退避重连、平台指令串行队列与唤起本机引擎、流式进度上报、终态/取消/超时回执、401 失效转未配对、解绑、允许平台唤起引擎开关、最近执行报告展示、平台模型同步适配器（一期服务端恒回 `grantUnchanged=true` 空转，适配器就位但不会被触发写入）。
   - **Scope B（本期明确不合入）**：手机 ⇄ 电脑直连（`direct_link.dart`/`direct_rtc.dart`/`lib/link/peer_link.dart`/`lib/remote/direct/`）、手机给电脑下发指令（`awbot_command.dart`/`host_command_page.dart`/`plus_panel.dart` 挂接）、电脑工作区/会话镜像（`awbot_browse.dart`）、中继隧道与多电脑台账（`AWBotHostLedger`/`DirectHostStore`/`hosts_state.dart` 与 `connection_state.dart` 的 AWBot 直连注入）。

---

## 一、为什么这样切（侦察结论：不整拷 `lib/awbot/`）

两棵树实测结构：

| 层 | `awbot-app` 1.8.5+2（源） | `dsh-go` 2.3.3+1（本仓底座） | 结论 |
|---|---|---|---|
| 包名 | `name: dsh_app` | `name: dsh_app` | **包名完全一致**，`import 'package:...'` 无需改名 |
| 协议内核 | `packages/awbot_link`（独立本地 path 包，`0.1.0`，`publish_to: none`） | `packages/` 下只有 `dsh_client`/`dsh_remote` 等，无 `awbot_link` | **`packages/awbot_link` 原样整包拷贝**，零三方运行时依赖、零 Flutter 依赖 |
| App 胶水 | `lib/awbot/`（11 个文件，其中 `awbot_state.dart` 1,933 行混入了直连电脑/中继/隧道/多主机台账） | 无 `lib/awbot/` | **不整拷、不硬删 1,933 行**：只挑 2 个已验证兼容的适配器原样用，控制器用纯接口重新写一层干净的 Riverpod 胶水 |
| UI | `lib/ui/awbot/` 5 文件 + `lib/ui/common/danger_confirm_dialog.dart` | 无上述 5 文件，也无 `danger_confirm_dialog.dart` | 拷入并按 §四 做精确小改（Scope B 块删除，远端配对 `route` 签名适配） |
| 原生 Android | `MethodChannel('dsh/app')` 上新增了 `awbotForeground`、`awbotDeviceCaps` 与 `AWBotLinkService` | `MainActivity.kt:255` **已有 `initializePairingScanner`**（相册识码可用）；未实现 `awbotForeground`/`awbotDeviceCaps` | `AWBotForeground` 源码已捕获 `MissingPluginException` 优雅降级，P0 不改原生代码即可跑；后台前台服务保活列为 P1 可选增强 |
| l10n 分片 | `lib/l10n/parts/awbot_{zh,en}.arb` 仅 zh/en 两语；`awbot` 分片共 128 键与 dsh-go **0 撞键** | `l10n_merge.py` 强制 6 语言（`zh,en,ja,ru,es,ko`）齐全且每个 key 只出现在一个分片、每种语言都有 | 必须生成 6 语言 `awbot_*.arb`（或按实际引用键集裁剪后补齐 6 语言），外加 6 个 `search_*.arb` 各加 1 键 `searchKwAWBot` |

### 1.1 `packages/awbot_link` 内部结构（整包原样用，含测试）

- `pubspec.yaml`：`environment.sdk: ^3.11.0`（被本仓 Dart `^3.13.4` 满足）；**无 `dependencies` 段**，仅 dev_dependencies `lints ^6.0.0`、`test ^1.26.0`。
- `lib/awbot_link.dart`（barrel）导出 `src/` 下 10 个文件（共约 1,483 行）：
  - `api.dart`：`AWBotApi`（封装 `/api/public/awbot/*` 全部请求与 `ok==true` 信封校验）。
  - `transport.dart`：`AWBotTransport` 接口、`HttpAWBotTransport`（基于 `dart:io` `HttpClient`，含 `normalizeBaseUrl` 公网强制 https/仅局域网放行 http 校验、`allowInsecureCertificates()` 仅私有地址可放宽证书、`close()`）、`AWBotApiException(status, message)`（`unauthorized` ⇔ `status==401`）、`AWBotReply`。
  - `pairing.dart`：`AWBotPairPayload`（`parse(raw)` 解析二维码 JSON）、`AWBotPairer`（`restore()`/`signIn()`/`signOut()`/`pairWithCode(code)`）。
  - `link.dart`：`AWBotLinkStatus { unpaired, starting, online, retrying, stopped }`、`AWBotLinkState`（`status, detail, pointsBalance, queued, runningTitle, reports`，`isOnline`，`copyWith`）、`AWBotLink`（`start()/stop()/unbind()/dispose()`、`state`、`changes` 广播流、`runner`、`minRetryDelay=5s`、`maxRetryDelay=60s`）。
  - `runner.dart`：`CommandRunner`（`allowWake`、`flushInterval=800ms`、`maxChunkChars=3800`、`run()` → `RunningCommand`）、`CommandReport(commandCode, status, detail)`（`status` 为 `'done'|'failed'|'canceled'`）。
  - `agent.dart`：`PlatformAgent` 接口（`wakeIfNeeded({required bool allowed})`、`session()`、`send(sessionId, instruction, {required String requestId})`、`follow(sessionId)`、`cancel(sessionId)`、`enginePhase`）与 `AgentEvent` 密封类（`AgentDelta`/`AgentNotice`/`AgentBlocked`/`AgentSettled`）。
  - `model_sync.dart`：`PlatformModelWriter` 接口（`upsert(PlatformModel)`/`remove()`）、`PlatformModel`、`AWBotModelSync`（`static const route = 'awbot-platform'`，`acceptGrants` 开关；`reply.grantUnchanged` 为 true 时第一行即短路返回 false）。
  - `models.dart`：`DispatchedCommand`、`ModelGrant`、`HeartbeatReply`、`PlatformProfile`（`empty`）、`PairOutcome`、`readString/readInt/readMap/readList/pointsOf`。
  - `store.dart`：`AWBotKeyValueStore`/`AWBotSecretStore` 接口、`AWBotStore(secrets:, prefs:)`（含 `claim(commandCode)` 幂等去重、最近 200 个 `commandCode` 持久化）。
  - `direct.dart`：`AWBotDirectPayload`（62 行纯 JSON 解析，无网络副作用；因 barrel 导出它，**保留在包内不动**，只是 App 胶水不调用它）。
- `test/`：9 个纯 Dart `package:test` 测试文件（`api_test`、`link_test`、`pairing_test`、`runner_test`、`model_sync_test`、`store_test`、`direct_test` 等），**装好 Dart/Flutter SDK 后可直接 `dart test` 全绿验证协议内核未受损**。
- 拷贝时**不拷 `pubspec.lock`**（库包由 `dart pub get` 本地解析；与本仓 `.gitignore` 规则对齐）。

### 1.2 已核实的 `awbot_link` 精确签名（写胶水层照此调用，勿凭记忆）

```dart
AWBotStore({required AWBotSecretStore secrets, required AWBotKeyValueStore prefs})

AWBotApi(AWBotTransport transport, {String? sessionToken, String? hostToken})
// api.sessionToken / api.hostToken 为可写 String? 字段

HttpAWBotTransport(String baseUrl, {HttpClient? client, Duration timeout = const Duration(seconds: 20)})
// .close()

AWBotPairer({required AWBotApi api, required AWBotStore store, Map<String, Object?> deviceInfo = const {}})
// .restore() -> Future<bool>; .pairWithCode(String code) -> Future<PairOutcome?>

AWBotModelSync({required PlatformModelWriter writer, required AWBotStore store,
  String displayName = ..., bool acceptGrants = true})

AWBotLink({required AWBotApi api, required PlatformAgent agent, required AWBotStore store,
  required AWBotModelSync models, String platform = 'android', String clientVersion = '',
  Future<Map<String, Object?>> Function()? extraCaps})
// link.runner.allowWake 可写；link.changes 为 Stream<AWBotLinkState>；link.state 为当前快照
```

App `AWBotApi` 期望的服务端响应信封（**App 侧约定，记录在此供 App 联调 mock 使用**）：HTTP `<400` **且** JSON `json['ok'] == true` 才算成功；失败读取 `json['message']` 抛 `AWBotApiException(status, message)`；`status==401` 触发链路撤销（`_revoked`）转 `unpaired`。
App 调用的子路径（均以 `POST $baseUrl/api/public/awbot<suffix>` 发出）：
- `/login`（`{username,password}`）、`/session`（Bearer `sessionToken`）
- `/pair/qr`（`{code, deviceInfo}`，无鉴权，用一次性 QR 配对码换令牌）
- `/heartbeat`（`x-bot-token` 头，body `{platform, clientVersion, caps, needGrant?}`）
- `/progress`（`x-bot-token` 头，body `{commandCode, text, acpSessionId?}`）
- `/result`（`x-bot-token` 头，body `{commandCode, ok, text, errorMessage, elapsedMs, canceled?, failReason?, acpSessionId?}`）
- `/logout`（`x-bot-token` 头）

> **clean-room 提示**：上面这段是 App 客户端期望的接口形状，只留在本 AGPL 仓。服务端实现（`/srv/aiworkin`）**不得照抄本文档字段表施工**，必须由服务端自己的 S0 黑盒抓包（抓原版 v1.8.5 APK 真实报文，及抓本仓编译 APK 发出的网络报文）独立定稿——两端通过黑盒网络观测汇合验证。

---

## 二、文件清单与所有权（多智能体互斥，严禁越界写他人文件）

所有操作在 `/srv/jhwx-app` 内进行；**禁止**改 `/srv/aiworkin` 任何代码文件。参考源根目录记为 `AWB=/srv/jhwx-app-upstream-ref/awbot-app`，本仓根记为 `APP_REPO=/srv/jhwx-app`。

### 切片 P0（前置：无需 Flutter SDK 即可做）

- 主会话已完成两树 100% 落盘、哈希核对、基线 `c642005` 提交、本文档与 `UPSTREAM_SOURCE.md`。

### 切片 A1 — 纯 Dart 协议包与 `pubspec.yaml`（智能体 A，独占）

| 动作 | 目标路径（相对 `APP_REPO`） | 来源与规则 |
|---|---|---|
| 整目录复制 | `packages/awbot_link/` | 从 `AWB/packages/awbot_link/` 拷 `lib/`（含 `direct.dart`）、`test/`、`pubspec.yaml`、`analysis_options.yaml`；**不拷 `pubspec.lock`**、不拷 `.dart_tool` |
| 修改 | `app/pubspec.yaml` | `dependencies:` 中 `dsh_client: { path: ../packages/dsh_client }` 相邻处加一行 `awbot_link:`，`path: ../packages/awbot_link`（对齐该文件现有 YAML 缩进风格） |

- **不改** `app/pubspec.lock` 手填内容（留给装好 SDK 后 `flutter pub get` 自动更新）。
- 不新增任何三方包依赖：实测 `awbot_link` 零三方运行时依赖；App 侧用到的 `mobile_scanner ^7.5.0`、`image_picker ^1.2.4`、`http ^1.6.0`、`cryptography ^2.9.0`、`shared_preferences`、`flutter_secure_storage`、`flutter_riverpod ^3.4.3`、`crypto` **本仓 `app/pubspec.yaml` 已全部存在且版本与 awb 一致**。`awb` 多出的 `camera`、`scrollable_positioned_list`、`cupertino_icons` **不需要引入**。

### 切片 A2 — `app/lib/awbot/` 胶水层（智能体 B，独占 `lib/awbot/` 新文件）

只建以下 **5 个文件**（**严禁**创建 `direct_link.dart`/`direct_rtc.dart`/`awbot_browse.dart`/`awbot_command.dart`/`peer_settings.dart`/`relay_pairing.dart`）：

1. **`app/lib/awbot/awbot_stores.dart`（新写，约 45 行）**
   参考 `AWB/app/lib/awbot/awbot_stores.dart` 前段两个类，去掉 `import 'awbot_command.dart'` 与其后全部 `DirectHost*`/`AWBotHostLedger*` 定义：
   - `class AWBotPrefs implements AWBotKeyValueStore`：`const AWBotPrefs()`；`read(key)` → `(await SharedPreferences.getInstance()).getString(key)`；`write(key, value)` → `value==null ? remove(key) : setString(key, value)`。
   - `class AWBotVault implements AWBotSecretStore`：`const AWBotVault([this._storage = const AppSecureStorage()])`；`read(key)` → `_storage.read(key: key)`；`write(key, value)` → `_storage.write(key: key, value: value)`。
     - 已实测本仓 `lib/secrets/secure_storage.dart` 有 `const AppSecureStorage([...])`，签名 `read({required String key})`、`write({required String key, required String? value})` 完全匹配。
   - 常量：`const awbotAllowWakeKey = 'awbot.allowWake';`、`const awbotLinkedKey = 'awbot.linked';`（写入 key 名与原版一致，不冲突）。

2. **`app/lib/awbot/awbot_agent.dart`（拷自 `AWB` 220 行版后做 2 处小删改）**
   - 已实测其依赖在本仓 2.3.3 全部存在：`localConnectionProvider`/`HostConnection.client`（`connection_state.dart`）、`localRuntimeProvider`（`runtime_state.dart`）、`RuntimePhase`（`runtime_bridge.dart` 导出 `notInstalled/installing/installed/starting/running/stopping/error`）、`EngineControl.ensureStarted(_ref.container)`（`engine_control.dart`）、`createSessionInWorkspace(client, workspaceForNewSession(_ref))` → `SessionCreated.sessionId`（`workspaces_state.dart`）、`client.renameSession`、`client.prompt(sessionId, instruction, requestId: requestId)`、`client.watch(sessionId)`、`client.cancel(sessionId)`、`DshRemoteException.code`，以及全部事件类 `TurnStartedEvent/UserMessageEvent/AssistantChunkEvent/TextDeltaChunk/ToolCallEvent/ApprovalAskedEvent/AssistantMessageEvent/TurnEndedEvent`。
   - **删改 1（审批安全 + 去 analyzer 告警）**：平台下发的任务**绝不自动批准手机工具**。删除 `follow` 的可选参数 `{bool autoApprovePhoneTools = false}` 改成签名 `Stream<AgentEvent> follow(String sessionId)`（精确对齐 `PlatformAgent` 接口）；删除整个 `_answerApproval` 方法；`case ApprovalAskedEvent(:final toolName, ...)` 分支统一只 `out.add(AgentBlocked(appL10n.awbotNoticeApproval(toolName)))`（审批留给手机屏幕前的人，平台侧收到 `blocked` 不当作终态失败——与 `agent.dart` 注释契约一致）。
   - **删改 2（界面会话名换皮）**：`session()` 里 `client.renameSession(created.sessionId, appL10n.awbotSessionTitle)` 保留不动（标题由 `awbot_*.arb` 的 `awbotSessionTitle` 在 l10n 换皮阶段统一改为「江湖万相」相关文案，Dart 代码不动）。若 `_answerApproval` 删除后 `package:flutter/foundation.dart' show debugPrint` 不再被引用，删掉该未用 import。

3. **`app/lib/awbot/awbot_models.dart`（可原样拷自 `AWB` 92 行）**
   - 已实测本仓全部符号兼容：`ClientProviderBackend(client, isLocal: true, hostLabel: ...)` 构造签名一致（位于 `lib/state/provider_backend.dart`，由 `providers_state.dart` export）；`read/create/update/remove/storeKey/clearKey` 签名一致（`update(String id, {ProviderApi? api, ...})` 与源码调用匹配）；`ProviderApi/ProviderProfile/ProviderModelSpec/deriveProviderKeyRef` 均由 `providers_state.dart` 从 `dsh_client` 导出；`customProvidersProvider`（`providers_state.dart`）、`modelCatalogProvider`（`models_state.dart`）、`settingsProvider.notifier.saveProviderKey/removeProviderKey`（`settings_state.dart`）、`appL10n.commonThisPhone` 全部存在。
   - 一期服务端恒回 `grantUnchanged: true`，`AWBotModelSync.apply` 会立即短路，不会写入任何真实 API Key；同时绝不在日志中打印 `ModelGrant.apiKey`。

4. **`app/lib/awbot/awbot_foreground.dart`（可原样拷自 `AWB` 52 行）**
   - `MethodChannel('dsh/app')` 的 `awbotForeground`/`awbotDeviceCaps` 在原生端未实现时会抛 `MissingPluginException`，源码已 `catch on MissingPluginException` 降级为空操作/空 map，前台功能不受影响。

5. **`app/lib/awbot/awbot_state.dart`（新写精简控制器，约 380–450 行）**

   必须精确提供以下公开契约（供 4 个 UI 文件与 `app.dart` 调用——已逐一从 UI 源码核对方法名与参数个数）：

   **A. 状态类与 Provider**
   - `class AWBotUiState` 字段（全部 `final`，构造带默认值，`copyWith` 或显式重建）：
     - `bool ready`（默认 `false`；存储恢复完成后置 `true`）
     - `String baseUrl`（默认 `''`）
     - `bool hasDeviceToken`（默认 `false`）
     - `bool signedIn`（默认 `false`，本期免登录配对流程恒可为 false）
     - `PlatformProfile profile`（默认 `PlatformProfile.empty`，来自 `package:awbot_link/awbot_link.dart`）
     - `AWBotLinkState link`（默认 `const AWBotLinkState(status: AWBotLinkStatus.unpaired)`）
     - `bool allowWake`（默认 `true`）
     - `bool modelSynced`（默认 `false`）
     - `String desktopHost`（默认 `''`——保留此字段可让 `awbot_page.dart` 的桌面主机名展示块原样编译，纯展示、零直连依赖；扫 `awbotdsh-pair` 组合码时可填入 `payload.hostName`，扫平台码为 `''`）
     - getter：`bool get platformLinked => hasDeviceToken;`、`bool get running => hasDeviceToken && link.status != AWBotLinkStatus.stopped && link.status != AWBotLinkStatus.unpaired;`
   - Provider 声明：`final awbotProvider = NotifierProvider<AWBotController, AWBotUiState>(AWBotController.new);`（Riverpod 3 写法与本仓 `NotifierProvider` 一致）。

   **B. `AWBotController extends Notifier<AWBotUiState>` 公开方法（签名必须与 UI 调用一致）**
   - `setBaseUrl(String raw)`：先 `normalizeBaseUrl(raw)`（非法地址抛 `ArgumentError`，UI 会捕获并提示）；若当前 `state.hasDeviceToken` 且规范化后站点与 `state.baseUrl` 不同 → 抛 `StateError('已绑定设备，请先解绑后再更换站点地址')`（防止不重启 transport 导致新旧站点串线）；否则持久化 `store.writeBaseUrl(...)` 并更新 `state.baseUrl`。
   - `pairWithCode(String site, String code)`（注意 UI 传 **2 个参数**）：
     1. `final uri = normalizeBaseUrl(site);` 校验 `code.trim().isNotEmpty`；
     2. 若已 `hasDeviceToken`，先 `await _link?.stop()`；
     3. 关闭旧 transport，建立新 `HttpAWBotTransport(site)` → 新 `AWBotApi(transport)` → `AWBotStore`；`await apiStore.writeBaseUrl(site)`；把 `api` 与 `store` 赋给当前会话字段；
     4. 调 `AWBotPairer(api: api, store: store, deviceInfo: deviceInfo).pairWithCode(code.trim())`（内部已调 `/pair/qr` 并把 `awb_` token 写入 `AWBotVault`）；若返回 `null`（`paired != true`）抛 `StateError(...)` 让 UI 显示配对未完成；
     5. 成功后组装/重启 `AWBotLink`（`runner.allowWake = state.allowWake`），更新 `state`（`hasDeviceToken = true`、`ready = true`、`desktopHost = ''`、`baseUrl = site`），并自动 `unawaited(link.start())`（与原版配对即上线体验一致），写 `prefs` `awbot.linked = true`。
   - `pairFromScan(String raw)`：先 `AWBotPairPayload.parse(raw)`（非本平台码抛 `FormatException`）。**兼容策略**：无论 `type=='awbot-pair'` 还是 `'awbotdsh-pair'`，只取 `payload.site` 与 `payload.code` 调 `pairWithCode(payload.site, payload.code)`；`desktopHost` 填 `payload.hostName`（仅展示）。不触发任何电脑直连配对。
   - `setLinked(bool linked)`：`linked == true` 且 `state.hasDeviceToken` → 确保 `_link` 已建并 `await _link!.start()`，持久化 `awbot.linked = true`；`false` → `await _link?.stop()`，持久化 `awbot.linked = false`。
   - `setAllowWake(bool allowed)`：更新 `state.allowWake`、写 `awbot.allowWake`，若 `_link != null` 设 `_link!.runner.allowWake = allowed`。
   - `unbind()`：`await _link?.unbind()`（`awbot_link` 内部会请求 `/logout`、清 store 内 hostToken 等，具体行为有 `packages/awbot_link/test/link_test.dart` 覆盖）→ `await _link?.dispose()` → 关闭 `_transport` → 显式确保 `store.writeHostToken(null)`、`store.writeSessionToken(null)`、清除 `awbot.linked` → 把 `state` 重置为未配对初始态（`baseUrl` 保留当前站点地址方便再次配对，`link` 置 `AWBotLinkStatus.unpaired`）。若 `/logout` 网络失败也要保证本地令牌被清除（避免用户点解绑后仍被后台拉起——建议先 `stop()` 再尝试 `unbind()` 的远端登出并捕获网络异常后清理本地态，或先本地清理再 best-effort 远端登出，二选一并写明注释）。

   **C. 顶层辅助函数（供 `awbot_scan_page.dart` 调用）**
   - `bool isAWBotPairingText(String raw)`：`try { AWBotPairPayload.parse(raw); return true; } on FormatException { return false; }`（只含平台码/组合码解析，不含 Scope B 的 `AWBotDirectPayload`）。**不要**定义 `embeddedRelayText`。

   **D. 内部组装要点（主会话收口审查重点）**
   - `deviceInfo` 建议包含 `{'platform': ..., 'model': ..., 'appVersion': AppInfo.version}`（具体字段名以服务端 S0 抓包最终确认为准——与原版对齐字段名！）。
   - `_buildLink()`：`EngineAgent(ref)` + `EngineModelWriter(ref, session: agent.session)` + `AWBotModelSync(writer:..., store:..., displayName:'江湖万相（自动同步）')` + `AWBotLink(api:..., agent:..., store:..., models:..., platform: Platform.isAndroid ? 'android' : 'ios', clientVersion: AppInfo.version, extraCaps: _foreground.deviceCaps)`；设置 `link.runner.allowWake = state.allowWake`；订阅 `link.changes.listen((ls) => state = state.copyWith(link: ls, modelSynced: ...))`；前后台切换时调用 `_foreground.show/hide`（失败无害）；`ref.onDispose` 里取消订阅、停 `link`、调 `_foreground.hide()`、`transport.close()`。
   - `build()` 中返回初始 `AWBotUiState` 后立即触发一次异步 `_restore()`（用 `Future.microtask` / 不阻塞 `build`）：读 `awbot.allowWake`、调 `store.readBaseUrl()`、`pairer.restore()` 恢复 `sessionToken`/`hostToken`，有 `hostToken` 则重建 `_link` 并若 `awbot.linked != false` 自动 `start()`；完成后 `state = state.copyWith(ready: true, hasDeviceToken: ..., baseUrl: ...)`。并发保护：用 `_restoreFuture` 或操作代次（generation counter）防止用户刚进页面就点配对/解绑时被迟到的 `_restore` 覆盖状态（**这是最常见的异步竞态 bug，必须在代码审查里专门检查**）。
   - 严禁在任何 `debugPrint`/日志中输出 `hostToken`、`sessionToken`、`apiKey`（引擎侧 `EngineAgent` 原代码有 `debugPrint` 带 `$approvalId`/`$error`，删 `_answerApproval` 后已一并移除）。

### 切片 A3 — UI 与入口接线（智能体 C，独占下列文件）

| 目标文件 | 操作 | 精确规则 |
|---|---|---|
| `app/lib/ui/common/danger_confirm_dialog.dart` | 新建（原样拷） | `AWB/app/lib/ui/common/danger_confirm_dialog.dart` 47 行原样拷入。已实测其唯一外部依赖 `DshColors.danger`/`DshColors.onDanger`（在本仓 `lib/themes/semantic_colors.dart` 存在）与 `context.l10n.commonCancel` 均可用 |
| `app/lib/ui/awbot/awbot_pair_page.dart` | 新建（基本原样） | 141 行原样拷入即可编译：只调用 `state.baseUrl`、`state.hasDeviceToken`、`pairWithCode(site, code)`、`AWBotScanPage.route()`，全部为切片 A2 契约；所有 import 在本仓均存在 |
| `app/lib/ui/awbot/awbot_scan_key.dart` | 新建（原样） | 35 行原样拷入：`GlassIconButton`（`page_frame.dart:336`）、`GlassTier.pill`（`glass.dart` 由 `theme.dart` 导出）、`AppIcons.qrCode` 均已核实存在。**P0 不挂抽屉**（避免改 `sessions_drawer.dart`），文件先备好供后续入口选用 |
| `app/lib/ui/awbot/awbot_scan_page.dart` | 新建（小改） | 222 行拷入后改 2 处：① 删 `_take` 第 65–80 行的旧远端配对分支里 `push<bool>(RemotePairingPage.route(initialCode: raw))`（本仓签名是 `static Route<void> route({bool computers = false, String? link})`，无 `initialCode` 且返回 `Route<void>`）——改为：非 AWBot 码时 `await Navigator.of(context).push(RemotePairingPage.route(link: raw));` 然后 `if (!mounted) return; setState(() { _busy = false; _reported = false; }); await _controller.start(); return;`（若实测 `link:` 参数含义不符预期，退路是直接 `setState(_error = l10n.awbotScanInvalid)` 恢复扫描，零外部耦合，主会话收口定夺）；② 删 `catch` 里第 86–95 行 `embeddedRelayText` 回退块，直接进入 `setState` 报错并 `await _controller.start()`。`initializePairingScanner`（`MethodChannel('dsh/app')`）在本仓 `MainActivity.kt:255` **已实现**，相册识图可用；已核实 `AppIcons.files`、`AppShape.radiusLg`、`AppIcons.qrCode` 存在 |
| `app/lib/ui/awbot/awbot_page.dart` | 新建（精确删 Scope B） | 基于 `AWB` 511 行版，按下面 §四.1 清单删改 |

#### §四.1 `awbot_page.dart` 精确删改清单（以 `AWB` 行号对照，落盘后再按符号复核）

1. **删 import**（文件头部）：
   - `import '../../awbot/awbot_command.dart';`
   - `import '../../awbot/direct_link.dart';`
   - `import '../../link/peer_link.dart';`
   - 保留：`package:awbot_link/awbot_link.dart`（`AWBotLinkStatus`、`AWBotApiException`、`normalizeBaseUrl` 需要它）、`../../l10n/l10n.dart`、`../../awbot/awbot_state.dart`、`app_dialog.dart`、`app_sheet.dart`、`brief_notice.dart`、`danger_confirm_dialog.dart`、`overview_card.dart`、`sheet_title_bar.dart`、`settings_widgets.dart`、`page_frame.dart`、`app_icons.dart`、`theme.dart`、`awbot_pair_page.dart`。若 `awbot_scan_page.dart` 未在页内直接用，删掉该未用 import（原文件未直接 import `awbot_scan_page` 则不用管）。
2. **OverviewCard 的 3 徽标 Row（约第 53–61 行）**：只保留平台徽标一枚（`l10n.awbotBadgePlatform`、`state.platformLinked`），去掉 `awbotBadgeComputer`/`computerLinked` 与 `awbotBadgeReachable`/`interconnectLinked` 两枚（若保留 Row 包一枚 badge 也可，最简写法是直接把 `title:` 改为 `_LinkBadge(label: l10n.awbotBadgePlatform, on: state.platformLinked, colors: colors)`——`_LinkBadge` 本身可原样保留，已核实 `AppIcons.done`、`AppIcons.close`、`colors.success`、`colors.textTertiary` 均存在）。
3. **链接区 `SettingsSection(title: l10n.awbotSectionLink, ...)`（第 70–97 行）**：`AppIcons.cloud`（已核实存在）、`l10n.commonNotSet`（已核实存在）、`_editSite`、`_openPair` 保留；`if (state.desktopHost.isNotEmpty)` 块（约第 89–95 行）**保留即可**（因控制器 `AWBotUiState` 已提供 `desktopHost` 字段且 `AppIcons.computer` 若存在则保留——**施工时确认 `AppIcons.computer` 存在，不存在则把 `icon:` 改为 `AppIcons.phoneControl` 或删掉该纯展示块**）。
4. **删 `_DirectSection` 调用**：删第 98 行 `_DirectSection(state: state),`。
5. **保留设备区与指令区**：第 99–149 行 `awbotSectionDevice`（`allowWake` 开关调 `setAllowWake`、解绑调 `unbind`）与 `awbotSectionCommands`（用 `state.link.runningTitle`、`state.link.queued`、`state.link.reports`；`report.status` 与 `'done'/'canceled'/其他` 分支完全匹配 `CommandReport`）。已核实 `AppIcons.power/logout/running/queued/completed/stopped/failed` 全部存在，`SettingsSwitchTile` 存在。
6. **删依赖 Scope B 类型的顶层辅助函数**：删 `_commandLabel`（约 238–245 行）、`_commandIcon`（247–254）、`_summary`（257–260）、`_sentSummary`（263–267）、`_inboundSummary`（270–277）。
7. **保留 `_LinkBadge`（280–299）与 `_SiteSheet`/`_SiteSheetState`（443–510）**：`SheetTitleBar`、`SheetTitleBar.inset`、`AppShape.radiusLg` 均已核实存在。
8. **删 `_DirectSection` 与 `_DirectSectionState` 两个类**：删第 303–441 行整段。

#### §四.2 外部接线（3 个本仓已有文件的极小 diff）

1. **`app/lib/app.dart`**：
   - import 区加 `import 'awbot/awbot_state.dart';`
   - `_DshAppState.initState()` 中第 114 行 `ref.read(companionInitiativeProvider);` 之后紧邻插入：
     ```dart
     // 已配对的手机启动即恢复平台心跳监听，不必先打开设置页。
     ref.read(awbotProvider);
     ```
     （位置与原版 `awb` `app.dart` 完全一致，`ConsumerState` 中 `ref` 可用。）
2. **`app/lib/ui/settings/index/spots.dart`**：
   - `enum SettingsPageId` 在 `remote,` 之后加一行 `awbot,`（本仓只有 `settings_pages.dart:54` 一处对 `SettingsPageId` 做穷举 `switch`，无其他穷举点）。
   - `SettingsPageMeta` 列表中 `SettingsPageId.remote` 条目之后加（`_hosts` 为该文件内已有的主机分组 label，`spots.dart` 内部可见）：
     ```dart
       SettingsPageMeta(
         SettingsPageId.awbot,
         title: (l) => l.awbotTitle,
         group: _hosts,
         keywords: (l) => l.searchKwAWBot,
         freq: Freq.medium,
         links: const ['awbot'],
       ),
     ```
     （`SettingsPageMeta` 默认 `parent = SettingsPageId.hub`，`links` 注册 `dshgo://open/awbot` 深链。）
3. **`app/lib/ui/settings/index/settings_pages.dart`**：
   - 加 `import '../../awbot/awbot_page.dart';`（从 `lib/ui/settings/index/` 解析到 `lib/ui/awbot/awbot_page.dart`，路径已核对）。
   - `settingsPage` 的 `switch (id)` 里加一行：`SettingsPageId.awbot => const AWBotPage(),`。
4. **`app/lib/ui/settings/settings_screen.dart`（可选但推荐，设置首页「主机」组露出入口）**：
   - 在第 387–393 行 `spot: SettingsIndex.entry(SettingsPageId.remote)` 的 `SettingsTile` 之后插入：
     ```dart
            SettingsTile(
              icon: AppIcons.phoneControl,
              tint: SettingsHues.hosts,
              spot: SettingsIndex.entry(SettingsPageId.awbot),
              value: awbotOnline ? Text(l10n.awbotStatusOnline) : null,
              onTap: () => _push(context, const AWBotPage()),
            ),
     ```
     并在同方法上方定义 `final awbotOnline = ref.watch(awbotProvider.select((s) => s.link.isOnline));`（该方法中 `ref`、`l10n`、`_push` 均已核实可用，局部变量 `text` 是 `Label` 包装函数——若 `l10n.awbotStatusOnline` 类型与 `value` 的 `Widget?` 匹配，直接写 `value: awbotOnline ? Text(l10n.awbotStatusOnline) : null` 即可；若同组相邻行用的是 `text(...)` 包装，照抄相邻行写法）。同时文件头加 `import '../awbot/awbot_page.dart';`（相对 `lib/ui/settings/` 路径为 `../awbot/awbot_page.dart`）与 `import '../../awbot/awbot_state.dart';`。
   - 即使不加第 4 项，`SettingsPageId.awbot` 搜索与深链也已可用；加上第 4 项可保证手机用户在设置首页「主机」分组一眼看到入口。

### 严禁覆盖或修改的本仓文件（防回归红线）

- **绝不覆盖**以下在 `awb` 中存在但内容 DIFF 的本仓文件：`lib/remote/relay/dsh_remote_backend.dart`、`lib/remote/relay/webrtc_peer.dart`、`lib/runtime/runtime_bridge.dart`、`lib/runtime/runtime_state.dart`、`lib/secrets/secure_storage.dart`、`lib/state/*.dart`（除下述明确列出的 3 个 `ui/settings` 文件与 `app.dart` 外全部 `state/` 文件）、`lib/ui/common/app_dialog.dart`、`app_sheet.dart`、`overview_card.dart`、`sheet_title_bar.dart`、`lib/ui/common/settings_widgets.dart`（实际路径 `lib/ui/settings/settings_widgets.dart`）、`lib/ui/remote/pairing_page.dart`、`lib/state/hosts_state.dart`、`lib/state/connection_state.dart`、`lib/state/app_info.dart`（留到换皮波次专门改）、`lib/ui/account/account_page.dart`、`lib/ui/remote/remote_screen.dart`、`lib/ui/chat/widgets/plus_panel.dart`、`lib/ui/providers/providers_page.dart`、`lib/ui/onboarding/connect_page.dart`、`lib/state/hosts_state.dart`。
- 不拷入 `awb` 的 `app/lib/link/`、`app/lib/remote/direct/` 目录。

---

## 三、国际化（l10n）合并与换皮文案（切片 A4，智能体 D，独占 l10n 目录）

### 3.1 本仓规则（实测 `app/tool/l10n_merge.py`）

- 分片目录：`app/lib/l10n/parts/<area>_<lang>.arb`；本仓现有 **114 个 area × 6 语言 = 684 个分片文件**。
- 必需语言：`LANGS = ('zh', 'en', 'ja', 'ru', 'es', 'ko')`，zh/en 不够——**同一分片里出现的每个 key 必须在 6 种语言里全部存在，否则 `--check` 直接 exit 1 且不写任何文件**。
- 校验规则：lowerCamel key；跨分片 key 不可重复；占位符集合跨语言一致且与 `"@key": {"placeholders": {...}}` 元数据一致（无占位符的 key 不要画蛇添足写 `@key`，有占位符的必须把 `awbot_en.arb` 里的 `@key` 原样复制到 6 个文件）；ICU plural/select 合法。
- 产物入库：合并生成的 `app/lib/l10n/app_{zh,en,ja,ru,es,ko}.arb` 与 `app/lib/l10n/gen/app_localizations*.dart` **均被 git 跟踪**，必须一起提交（不能只提交 `parts/`）。
- 执行命令（在 `app/` 目录下运行，脚本路径是 `app/tool/l10n_merge.py`）：
  - 仅校验分片合法性：`python3 tool/l10n_merge.py --check`
  - 正式合并并生成 Dart：`python3 tool/l10n_merge.py`（内部调用 `flutter gen-l10n`，需要 `flutter` 在 PATH）

### 3.2 `awbot` 分片构造（键数已精确算过）

1. **用到的 l10n key 全集**：在 Scope A 最终保留的 Dart 文件（`lib/awbot/` 5 文件 + `lib/ui/awbot/` 4 文件 + `danger_confirm_dialog.dart` + 接线行）上扫描 `\b(?:l10n|appL10n)\.([a-z][A-Za-z0-9_]*)`，去重后：
   - 已在 `awbot_zh.arb` 中的 key（原始 10 文件候选测得 **72 个 `awbot` 分片键**，剔除 Scope B 专用文案后会略少，**以最终裁剪脚本实算为准**）放入新分片 `awbot`；
   - 已在本仓其他分片存在的 15 个公共键（如 `commonCancel/commonBack/commonInProgress/commonSave/commonSaved/commonCompleted/commonCancelled/commonFailed/commonFailedTryAgain/commonThisPhone/commonNotSet` 等）**不要**放进 `awbot` 分片（避免跨分片撞键）；
   - 原始 `awbot` 分片 128 键整体与本仓 0 撞键，所以也可保留全部 128 键——**但前提是所有用到的 `awbot_*.arb` 文件都含同样键集**。推荐**按实际引用裁剪**到 Scope A 用到的子集（约 65–75 键），少翻译、少死文案；裁剪后用正则再次核对代码里 `l10n.<k>` / `appL10n.<k>` 全部能在合并后的 `app_en.arb` 找到。
2. **6 语言文件生成**：
   - `awbot_zh.arb`：中文文案先沿用源 `AWB/app/lib/l10n/parts/awbot_zh.arb` 对应条目；其中涉及产品名的文案（`awbotTitle`、`awbotSubtitle`、`awbotSessionTitle`、`awbotStatus*`、`awbotModelSync*` 等）在 Phase C 统一替换为「江湖万相」口径（key 名不变）。
   - `awbot_en.arb`：从源 `awbot_en.arb` 提取子集（含原样 `@key` 元数据）。
   - `awbot_ja.arb`、`awbot_ru.arb`、`awbot_es.arb`、`awbot_ko.arb`：按 `awbot_en.arb` 翻译为日/俄/西/韩四语；保持 key 集合与 `@key` 完全一致，ICU 占位符名与类型不变（机器初译后由主会话跑 `python3 tool/l10n_merge.py --check` 硬校验）。也可以第一阶段先将 4 种语言暂用英文文案占位（`l10n_merge.py` 只校验结构不校验语种——合规可跑通），但建议直接给正式译文，避免外发 beta 出现英文混杂。
3. **`searchKwAWBot` 补入 6 个现有分片**：
   - 修改 `app/lib/l10n/parts/search_{zh,en,ja,ru,es,ko}.arb` 各加一行 `"searchKwAWBot": "..."`（无占位符，不带 `@` 元数据；先 grep 确认本仓确实没有 `searchKwAWBot`——已实测不存在）：
     - zh：`"AWBot,手机执行体,江湖万相手机"`（逗号分隔关键词是本仓 `search_*.arb` 惯例，参考 `searchKwRemote` 格式后照写）
     - en：`"AWBot,phone executor,agent phone"`
     - ja / ru / es / ko：对应译文关键词串（格式先参照各语言 `searchKwRemote` 分隔符）。
4. **CJK 字面量检查**：`python3 tool/l10n_scan.py --count lib/awbot lib/ui/awbot` 检查新增 Dart 文件中的中文字符串字面量；正常应只命中必要说明或为零——确属协议/引擎固定中文原因串的，在该行或上一行加 `// l10n:keep`（工具原生支持该标记），其余一律走 ARB。注释与 `awbot_link` 纯 Dart 包不在该默认扫描范围。
5. 运行 `python3 tool/l10n_merge.py` 重新生成 `app_*.arb` 与 `gen/app_localizations*.dart`，提交全部 6 个新分片、6 个 `search_*.arb` 修改和生成产物。

---

## 四、江湖万相换皮（Phase C，独立 commit/独立波次，不和 Phase A 混在一起）

> 原则：**换皮只改品牌文案 ARB 值、品牌常量、Android 配置与品牌资源；不改 l10n key 名、不改内部 Dart 类名（`AWBot*`/`awbotProvider` 作为内部标识保留）**，最大限度减少后续同步上游 `dsh-go` 的合并冲突。

| # | 位置 | 现状（本仓已核实） | 换皮动作 |
|---|---|---|---|
| C1 | `app/lib/state/app_info.dart` | `name = 'DSH Go'`（第 20 行）、`wordmark = 'DSH'`（第 24 行）；`officialRepo`/`officialRepoUrl`/`officialWebsiteHost`/`officialWebsiteUrl`/`author*`（第 34–48 行）指向上游 `ccch1mneyyy`、`go.chimneys.ai` 等 | `name` 改 `'江湖万相'`；`wordmark` 按抽屉 lockup 宽度定（建议 `'万相'` 或 `'江湖万相'`，配合 `brand_mark.dart` 实测不溢出）；`officialRepo`/`officialRepoUrl`/`officialWebsiteUrl`/`authorWebsiteUrl` 改为**自有开源仓地址与 `https://aijhwx.com`**（改掉上游 GitHub/X/B站作者外链或隐藏对应卡片，避免 About 页给上游导流）；`version` 默认值与 `pubspec.yaml` `version` 同步 bump（如 `3.0.0+1` 或 `1.0.0-jhwx` 系列——注意 `build-apk.sh` 校验 `version` 必须匹配 `^\d+\.\d+\.\d+(-...)?$`，用 `1.0.0` 最稳） |
| C2 | Android 包名与桌面标签 `app/android/app/build.gradle.kts` | 第 104 行 `namespace = "io.github.ccch1mneyyy.dsh_app"`、第 122 行 `applicationId = "io.github.ccch1mneyyy.dsh_app"`；第 124–128 行 `manifestPlaceholders["appLabel"]` else 为 `"DSH Go"` | `applicationId` 改为 `"com.aijhwx.app"`（反向域名对应 `aijhwx.com`，与原版 `awbot`、上游 `dsh-go` 均不同，三台 APK 可同机共存互不覆盖；`namespace` 可暂保留或同步改但需检查 `MainActivity.kt` package 声明，稳妥起见**只改 `applicationId` 不改 `namespace`**，Android `R` 类引用不受影响）。`appLabel` 的 `else -> "江湖万相"`，`sideBuild` 改 `"江湖万相测试"`，`runBuild` 改 `"江湖万相预览"` |
| C3 | 其他显示名资源 | `AndroidManifest.xml` 第 68 行 `android:label="${appLabel}"` 已走占位符；另有 `@string/companion_assistant_label`、`tile_new_chat`、`companion_widget_label` 等 | 在 `app/android/app/src/main/res/values*/strings.xml` 检查上述 string 值是否含 `DSH`/`DSH Go` 字样，改为「江湖万相」对应文案；iOS 若后续要出包同步改 `CFBundleDisplayName`（一期 P0 只做 Android） |
| C4 | 更新源（**防用户被升级回上游原版的关键项**） | `app/lib/update/update_config.dart`：`const updateRepo = 'ccch1mneyyy/dsh-go';`，`updateMirrorOrigin = 'https://go.chimneys.ai'`；同时支持 `--dart-define=DSH_UPDATE_FEED=` 与 `--dart-define=DSH_UPDATE_MIRROR=`（注释明确空字符串 = 无） | 双保险：① 代码里把 `updateRepo` 改为自有开源仓（若暂无私有仓 Release 计划，改成我们自己的公开 fork 仓）；② 构建命令固定追加 `-- --dart-define=DSH_UPDATE_FEED= --dart-define=DSH_UPDATE_MIRROR=`（关闭外部 feed 与镜像检查），直到我们自己的更新服务器就绪。否则用户装上后会被应用内更新器检查上游 GitHub Release 并提示下载原版 `DSH Go` 覆盖包！ |
| C5 | 品牌图形与启动图标 | `app/lib/ui/shell/brand_mark.dart`、`brand_glyph.g.dart`（生成器 `app/tool/make_brand_mark.py`）；`mipmap/ic_launcher`、`ic_launcher_night`、`ic_launcher_frost`、`ic_launcher_ink`；多桌面快捷方式 alias 在 `icons/LauncherIcons.kt` 与 `AndroidManifest.xml` 第 98–164 行 | ① 用 `app/tool/make_brand_mark.py` 按其 docstring 规范生成江湖万相品牌图形（主色可用江湖万相品牌青金/朱红，具体色值施工前出一张预览图给老板定）；② 替换 `mipmap` 启动图标位图；③ **严禁改动** `AndroidManifest.xml` 中各 activity-alias 的 `android:name` 和 `icons/LauncherIcons.kt` 的类名（Manifest 注释明确：launcher 快捷方式按名字引用，改名会导致已放桌面的图标失效） |
| C6 | 主题色（可选） | 配色体系在 `lib/ui/theme/accent.dart` 与 `lib/themes/` | 若调整默认主题色为江湖万相品牌色，注意会影响 golden 像素基线；按〇.2 约束，不擅自覆盖 golden 文件。一期换皮可先只改字标/图标/名称，保留 dsh-go 默认配色以减少像素漂移 |
| C7 | 分享/更新文件名细节 | `app/lib/share_code/conversation_html.dart` 第 24 行标题后缀含 `AWBot` 之类字样（以本仓 2.3.3 实际文本为准）；`app/lib/update/release.dart` `_apkAssetPattern` 为 `^(?:dsh-go\|AWBot\|awbot)-(.+)-(arm64\|x64)\.apk$` | 分享 HTML 标题后缀改 `江湖万相`；`build-apk.sh` 产出 APK 文件名沿用 `dsh-go-*`（内部文件名无需强改，避免牵动 `release.dart` 正则与构建产物路径；如老板要求对外下载文件名也叫 `jhwx-*.apk`，在 GitHub Release 上传时重命名资产，且同步把 `_apkAssetPattern` 加 `\|jhwx`） |
| C8 | `PROVENANCE.md` 与 README | 本仓基线无 `PROVENANCE.md`（上游 `dsh-go` 不带此文件，是 `awb` 后来加的）；`README.md` 是上游 DSH Go 介绍 | 本仓新建一份自己的 `PROVENANCE.md`（说明 fork 自 `dsh-go@9a2c6fe`、合入平台连接、按 AGPL-3.0 提供完整对应源码与构建命令），更新 `README.md` 开头为「江湖万相手机执行体（基于 dsh-go，AGPL-3.0）」与指向 `UPSTREAM_SOURCE.md`/实施清单的说明，保留上游 credits |
| C9 | 发行 APK 构建参数 | `tooling/build-apk.sh` 默认 release 带 star prompt（`--no-star` 关）、带鲸鱼娘 companion 包 `whale-girl.zip`（`--no-companion` 关，且缺失该 zip 时会报错） | 江湖万相 APK **必须**加 `--no-star --no-companion`：① 不弹上游点星引导；② 不打包上游非必要吉祥物资产（`ASSETS.md` 约定）。`test/` 下 1,072 张截图仍一张不少留在源码仓 |

---

## 五、签名、Runtime Bundle 与 APK 构建硬前置（侦察实测，务必提前准备）

### 5.1 工具链版本

- CI `.github/workflows/ci.yml` 锁定 **`FLUTTER_VERSION: 3.47.7`**（Dart SDK 满足 `app/pubspec.yaml` 的 `^3.13.4` 与 `packages/awbot_link` 的 `^3.11.0`）。
- 实测：**本机与 HK 当前 PATH 及 `/opt`、`/usr/local`、`/root` 常规路径均未安装 Flutter/Dart SDK**。
- `tooling/build-apk.sh` 找 `flutter` 的顺序：先看 `PATH`，找不到则 `source tooling/env.sh`（该文件被 gitignore，可在构建机上自建 `tooling/env.sh` 写 `export PATH=/opt/flutter/bin:$PATH`）。
- Android SDK / NDK / JDK：按 `app/android/app/build.gradle.kts` 与本仓 `docs/release.md` / CI 工作流准备；release 签名需离线保管的 `key.properties` + `.jks`（**绝不入库，绝不打印内容**）。本仓 `.gitignore` 已忽略 `key.properties`/`.jks`（提交前用 `git status --ignored` 再复核一次）。

### 5.2 Runtime Bundle（release APK 的硬前置，不能省）

- 本仓内嵌 DSH 引擎运行时（Ubuntu Base `24.04.5` + Node `24.22.3` + DSH `0.3.0-rc.2` + Python `3.12.15` + proot），由 `runtime/build-runtime.sh` 在 **x86_64 Linux 主机**上交叉组装（不执行异架构二进制），下载物全部有 SHA-256 pin。
- `tooling/build-apk.sh` 在 `--release` 构建前会强制执行 `python3 -I tooling/check_runtime_bundle.py <flavor...>` 预检，**`runtime/out/` 没有对应产物时 release 构建直接失败**；`--debug` 允许不带内嵌 runtime 先验 UI。
- 正确构建顺序（在 `APP_REPO` 根目录）：
  1. `bash runtime/build-runtime.sh`（不带参数一次产出全部 ABI 的 `runtime/out/<abi>/assets/runtime/rootfs-*.tar.xz`、`manifest.json`、`jniLibs/` 等；也可按脚本 usage 单出 `x86_64`）
  2. 联调先行（debug，可选 `--side` 并存安装不占正式包名）：
     `bash tooling/build-apk.sh --debug -f arm64 --side --no-star --no-companion`
     （注：脚本对 `--side`/`--run` 仅在非 release 分支处理环境变量——实测 `build-apk.sh` 中 `if ((side)); then [[ $mode == release ]] || die "--side is for release builds"`，**`--side` 只能用于 release**！因此 debug 联调直接用 `bash tooling/build-apk.sh --debug -f arm64 --no-star --no-companion`，release 并存验证才用 `bash tooling/build-apk.sh --release -f arm64 --side --no-star --no-companion`）
  3. 正式 release（arm64 手机真机）：
     ```bash
     bash tooling/build-apk.sh --release -f arm64 --no-star --no-companion -- \
       --dart-define=DSH_UPDATE_FEED= --dart-define=DSH_UPDATE_MIRROR=
     ```
     （模拟器 x64 换 `-f x64`。）

### 5.3 机器磁盘与内存现实约束（给老板的硬提醒）

- **本机（`/srv/aiworkin` 生产同树宿主机）**：
  - `/srv` 当前可用磁盘仅 **~7.1 GB**（落完两棵源码树与 `.git` 后）；
  - 本机内存有限且有 AGENTS.md 内存闸门与「不与 `safe-build` 并发」纪律；
  - **结论：不适合在本机做 Android release 全量构建**（Flutter SDK + Android SDK/NDK/Build-Tools + Gradle 缓存 + 双 ABI runtime rootfs `.work` 解包与压缩中间产物通常需要 **≥30–40 GB** 富余磁盘与 ≥8 GB 内存，且本机同时跑着生产 `wanxiang-api`/`wanxiang-web`）。
- **HK 机器**：磁盘富余（47 GB 可用），但总内存仅 **3,623 MB**（available ~2.7 GB）且跑着浏览器验收与别的重要服务，跑 Gradle release 编译 + Flutter 编译有 OOM 风险，且 AGENTS.md 规定 HK 仅作浏览器验收通道。**也不建议直接在 HK 跑重构建**。
- **构建落点裁决（2026-12-27 老板：走 GitHub Actions）**：已新增本 fork 自己的托管 workflow `.github/workflows/apk-hosted.yml`（`ubuntu-24.04`，上游 `runtime.yml` 同规格已验证可行；Flutter `3.47.7` / Gradle `9.3.1` / Temurin 17 全部沿用上游 CI 钉好的 action SHA）。手动触发：`gh workflow run apk-hosted.yml -f flavor=arm64 -f build_type=debug`，产物 `jhwx-<版本>-<abi>-<模式>.apk` + SHA256SUMS 以 artifact 保留 14 天。**debug 无需任何密钥随取随用**；release 需在 repo secrets 配本 fork 新建的签名四件套（`ANDROID_KEYSTORE_BASE64/_PASSWORD/ANDROID_KEY_ALIAS/ANDROID_KEY_PASSWORD`，Phase C 再生成）；beta 稳定 debug 键可选配 `ANDROID_DEBUG_KEYSTORE_BASE64`。推送 GitHub 远端属对外发布，待老板定仓库归属与命名后执行。
- **已落地补记（2026-12-27 晚）**：仓已建为 `github.com/aijhwx2026/jhwx-app`（public，deploy key `jhwx-builder` 写权限）；第四轮构建成功并自动挂 GitHub Release（`attach_release`，debug 用 `v<名>-debug+<sha7>` prerelease tag），**手机直链免登录**，例：`releases/download/v2.3.3-debug+f9b2b04/jhwx-2.3.3-arm64-debug.apk`（388MB，SHA256 `bccb89eb…0636b`）。当日 Termux 官方源轮换下架钉版 `proot_5.1.107.105`（上游同样钉此版本、亦会中招），已把两份 deb 按内容寻址命名入 `runtime/vendor/`（哈希与 pin 核对一致，来源 USTC 镜像），workflow 设 `RUNTIME_INPUT_STORE_URL=file://<workspace>/runtime/vendor`；runtime 缓存改为成功轮次也回写。失败诊断：`build-runtime`/`build-apk` 步失败时自动把尾部 60 行写进 run 页面摘要（公开可读，无需 token）。
- **推荐方案（历史比选记录）**：
  - 方案一：准备一台独立 x86_64 Linux 构建机（≥8–16 GB RAM、≥60 GB SSD、可访问 npm / Ubuntu 镜像与 pub.dev，装 Flutter 3.47.7 + Android SDK），把 `/srv/jhwx-app` clone 到构建机出 APK；
  - 方案二：使用 GitHub Actions（仓库自带 `.github/workflows/` CI 骨架，`FLUTTER_VERSION` 已 pin）在云端 runner 构建并跑 `packages/awbot_link` 的 `dart test` 与非 golden `flutter test`——但私有签名密钥要放 CI Secrets，且推送代码到远端需老板先批准；
  - 在本机仅做：源码合入、l10n 结构离线校验（`python3 tool/l10n_merge.py --check` 与 JSON/键集脚本）、**不依赖 Flutter 的全仓静态 grep/契约互核**。若仅为跑 `packages/awbot_link` 纯 Dart 单测（只需 Dart SDK，无需 Android SDK），可临时在 `/tmp` 或独立目录放 Dart SDK 跑完即清理（不占 Android 构建空间）——装前再核对 `df -h /` 与内存水位。

---

## 六、实施顺序与验收门

### 阶段顺序（每个阶段独立小 commit，截图全程不动）

1. **Phase A（Scope A 功能合入）**：A1（包+pubspec）→ A2（胶水层 5 文件）与 A3（UI+接线）与 A4（l10n 6 语言）并行写码（文件互斥）→ 主会话收口：跑 l10n `--check`、检查契约互调（A2 方法签名 vs A3 调用）、跑静态检查、commit。
2. **Phase B（工具链就绪后的自动验证）**：在选定构建机跑：
   - `cd packages/awbot_link && dart pub get && dart test`（协议内核自带单测全绿）
   - `cd app && flutter pub get`（生成/更新 `app/pubspec.lock`，提交锁文件）
   - `flutter analyze`（或 `dart analyze` 定向检查新增与改动目录，确保 0 error；历史 lint info 不新增）
   - `cd packages/awbot_link && dart test` 与 `app/` 下非 golden 定向测试（涉及改动的 `app.dart`/settings 相关测试文件优先跑；全量 `flutter test` 按 CI 分片方式运行，跳过或单独核对 golden 像素测试，**严禁删 golden 图片或改测试排除列表来掩盖真实失败**——若有非 golden 测试因接线 `ref.read(awbotProvider)` 在 widget test 容器里多实例化而失败，应检查测试 `ProviderScope` 是否需要覆盖或调整 `_restore` 的惰性触发条件，修代码而非删测试）
   - `python3 tool/l10n_merge.py --check` 与 `python3 tool/l10n_scan.py lib/awbot lib/ui/awbot`
3. **Phase C（江湖万相换皮）**：按 §四 执行并单独 commit；出 debug APK 真机看桌面图标、名称、抽屉字标、关于页、设置入口（视觉验收截图发老板过目）。若需更新 golden 基线，先报批。
4. **端到端真机联调（需 `/srv/aiworkin` W1 服务端 S0–S8 完成后）**：
   - 在 `app` 设置「主机」入口进入「手机执行体」页 → 填站点地址（联调环境或 `https://aijhwx.com`）→ 平台生成配对码/二维码 → 手机扫码或手输 `QR...` 码配对成功 → 设备在线（心跳 5s）→ 站内发一条 prompt → 手机本地引擎拉起并在「江湖万相」专用会话执行（审批弹窗在手机本机确认）→ 流式进度与终态回执正确落账 → 站内取消 → 手机收 `stop` 回 `canceled` → 关闭「允许唤起」开关后引擎未运行时正确回 `engine_off` 提示 → 解绑后令牌失效，再用旧 token 请求返回 401 自动转未连接。

### 主会话双遍自检清单（沿用仓库纪律）

- 第一遍：`git status` 范围核对、1,072 张 `app/test/*.png` 数量核对（`find app/test -name '*.png' | wc -l` == 1072 或在后续允许新增的前提下不少于 1072 且原文件零删除：`git diff --name-status c642005 -- 'app/test/*.png' | grep '^D'` 必须为空）、`l10n_merge.py --check` 通过、`dart test`（工具链可用后）、APK 产物 `sha256sum` 与版本号记录、真机联调全链路通过。
- 第二遍：`git diff` 逐文件复核未越界、未碰禁改区（§二清单）、未把 Scope B 文件拖入、`grep -rn "apiKey\|hostToken" app/lib/awbot` 确认无打印 token/key 的日志、无 `debugPrint` 输出凭据、`key.properties`/`.jks` 未入库、`LICENSE`/`THIRD_PARTY_NOTICES.md` 未删、未向任何远端 push。

---

## 七、回滚

- Phase A / Phase C 各自独立 commit，回滚用 `git revert <commit>` 即可；`packages/awbot_link` 与 `lib/awbot` 均为新增目录，`applicationId` 未改前安装的 debug 包卸载即可。
- 若 Phase C 已改 `applicationId` 为 `com.aijhwx.app` 后再改回旧包名，系统会视为两个不同应用（数据不共享），需卸载新包——因此 **`applicationId` 一经对外发正式版即永久固定，不再变更**。

---

## 八、Phase A 完成回填（2026-12-28）

- 提交序列：`92b61d0` A1 协议包（含参考仓钉版 `pubspec.lock`，缺它会导致 `runner_test` 一项在新版依赖下失败）→ `6aba663` A2 适配层 → `c55378c` A3 UI+六语 l10n → `88ebab5` 设置页接线 → `723f224` 工作流裁剪 → `cce980b` ci.yml iOS 引用清理+金样 4 张 → `ae0302f`/`b01e7dc` 配对页图标修复。
- 本地验证：`awbot_link` `dart test` 63/63；`dart analyze lib/awbot lib/ui/awbot + 接线文件` 无告警；`l10n_merge.py`（merge+gen-l10n）与 `--check` 通过；`l10n_scan` 0 违规；金样 `git diff --name-status c642005 -- 'app/test/*.png' | grep '^D'` 为空（1,072 张零删除，仅 4 张 M：`settings_hub_full_{dark,light}`、`settings_bottom_{dark,light}`，均为 hosts 分组新增「AWBot 手机」行所致）。
- CI（GitHub Actions，commit `b01e7dc`）：analyze / 生成文件检查 / Flutter 0–9 全部分片 / page·visit 拆分片 / Android JVM 全绿；仅 fork 既有失败 `Runtime, bridge and memory replay`（Phase A 之前的 `e63339f1` 轮即红，与本批无关，待专项）。一轮 `Flutter 6` 失败经本地整分片复跑证伪，属 CI 偶发。
- 产物：Release `v2.3.3-debug+b01e7dc`，`jhwx-2.3.3-arm64-debug.apk` 388,599,240B，SHA256 `58d8fa96ddd8876bed457cd909432507865d696becc406047b3307de83e9a2cf`；国内镜像 `https://dl.aijhwx.com/downloads/jhwx-2.3.3-arm64-debug-b01e7dc.apk`（HK 回源，端到端哈希一致，EOCD 完整）。
- 本地金样重渲染环境要点：`/run/user/0` tmpfs 仅 727M 会致 "target device is full"，跑 `flutter test` 前需 `XDG_RUNTIME_DIR=/var/tmp/xdg-run TMPDIR=…`；字体须按 CI 钉版（NotoSansCJK 20230817+repack1-3 的 Regular/Bold/Light ttc + NotoColorEmoji v2.051，哈希 `72a635cb…e27b`）。
- 遗留：① `Runtime replay` 既有红待查（多为 fork 缺 vars/secrets）；② 概览卡「已扫码登录平台」分支未移植（dsh-go 2.3.3 卡片结构已改为账户阶段制，列入 Phase C 换皮时一并裁决）；③ 扫描页交棒电脑配对页因 `Route<void>` 拿不到结果，采用「返回即恢复扫描」，真机验收时看体验再定是否换路；④ 真机安装与配对全链路联调（需老板手机 + dev 后端 S0 抓包并行推进）。
