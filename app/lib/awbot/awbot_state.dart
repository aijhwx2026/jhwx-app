import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:awbot_link/awbot_link.dart';

import '../l10n/l10n.dart';
import '../state/app_info.dart';
import 'awbot_agent.dart';
import 'awbot_foreground.dart';
import 'awbot_models.dart';
import 'awbot_stores.dart';

/// Everything the connection page shows: the site, the device binding and what
/// the link is doing right now.
///
/// Scope A only — the phone talks to the platform over the cloud channel; there is
/// no direct-computer wiring behind these fields.
@immutable
class AWBotUiState {
  const AWBotUiState({
    this.ready = false,
    this.baseUrl = '',
    this.signedIn = false,
    this.profile = PlatformProfile.empty,
    this.hasDeviceToken = false,
    this.desktopHost = '',
    this.link = const AWBotLinkState(status: AWBotLinkStatus.unpaired),
    this.allowWake = true,
    this.modelSynced = false,
  });

  /// False until the stored site, session and device token have been read.
  final bool ready;
  final String baseUrl;

  /// An account session is on the phone (免登录配对流程下恒为 false；保留字段
  /// 供账号会话恢复与页面展示，行为与原版一致).
  final bool signedIn;
  final PlatformProfile profile;

  /// The device token is here: the heartbeat loop runs whether or not the page is open.
  final bool hasDeviceToken;

  /// 扫 AWBotDSH 组合码时同一账号下的那台桌面主机；平台码为空。纯展示字段，
  /// 不携带任何直连能力。
  final String desktopHost;
  final AWBotLinkState link;

  /// A platform command may start this phone's engine (the page's switch).
  final bool allowWake;

  /// The granted platform model is in this phone's provider store.
  final bool modelSynced;

  /// 徽标：手机挂到了平台账号。
  bool get platformLinked => hasDeviceToken;

  bool get running =>
      hasDeviceToken && link.status != AWBotLinkStatus.stopped && link.status != AWBotLinkStatus.unpaired;

  AWBotUiState copyWith({
    bool? ready,
    String? baseUrl,
    bool? signedIn,
    PlatformProfile? profile,
    bool? hasDeviceToken,
    String? desktopHost,
    AWBotLinkState? link,
    bool? allowWake,
    bool? modelSynced,
  }) =>
      AWBotUiState(
        ready: ready ?? this.ready,
        baseUrl: baseUrl ?? this.baseUrl,
        signedIn: signedIn ?? this.signedIn,
        profile: profile ?? this.profile,
        hasDeviceToken: hasDeviceToken ?? this.hasDeviceToken,
        desktopHost: desktopHost ?? this.desktopHost,
        link: link ?? this.link,
        allowWake: allowWake ?? this.allowWake,
        modelSynced: modelSynced ?? this.modelSynced,
      );
}

/// Owns the AWBot Link for the life of the app: reads what the phone kept, starts the
/// heartbeat when a device token exists, and hands the pages the actions they need.
///
/// Booted once from `app.dart`, like the other app-lifetime services, so a paired
/// phone is already listening before the settings page is ever opened.
class AWBotController extends Notifier<AWBotUiState> {

  /// 设备自报信息（型号）：配对时随 deviceInfo 上报，平台台账按此显示设备名。
  /// 取不到不影响配对——平台会回落为「未命名手机」，可在站内台账改名。
  String _deviceModel = '';
  bool _deviceInfoLoaded = false;

  Future<void> _ensureDeviceInfo() async {
    if (_deviceInfoLoaded) return;
    _deviceInfoLoaded = true;
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      _deviceModel = info.model.trim();
    } on Object {
      _deviceModel = '';
    }
  }

  AWBotStore? _store;
  HttpAWBotTransport? _transport;
  AWBotApi? _api;
  AWBotPairer? _pairer;
  AWBotLink? _link;
  StreamSubscription<AWBotLinkState>? _linkChanges;

  /// 手机侧唯一的 Agent：平台指令都进同一个本机会话。
  EngineAgent? _phoneAgent;

  /// The notification text currently shown (Android), so a heartbeat that changes
  /// nothing does not talk to the shell every five seconds.
  String? _shownForeground;
  static const _foreground = AWBotForeground();

  /// 操作代次：改站点 / 配对 / 解绑时自增。[_restore] 在开头记录代次，每个 await
  /// 之后核对——用户刚进页面就点了配对或解绑时，迟到的恢复必须整体作废，而不是把
  /// 新状态盖回旧数据（异步竞态守卫，本页最常见的 bug 来源）。
  int _epoch = 0;

  /// The platform only accepts these two from a phone.
  static String get platform => Platform.isAndroid
      ? 'android'
      : Platform.isIOS
      ? 'ios'
      : Platform.operatingSystem;

  @override
  AWBotUiState build() {
    ref.onDispose(_disposeAll);
    unawaited(_boot());
    return const AWBotUiState();
  }

  EngineAgent get _agent => _phoneAgent ??= EngineAgent(ref);

  /// The last model-sync failure, for the page; null after a success.
  String? get modelError => _link?.models.lastError;

  AWBotStore _ensureStore() => _store ??= AWBotStore(secrets: const AWBotVault(), prefs: const AWBotPrefs());

  Future<void> _boot() async {
    final epoch = _epoch;
    try {
      await _restore(epoch);
    } on Object {
      // Preferences or the keystore unavailable: the page opens as 未配对 rather than
      // waiting for a boot that will not finish.
      if (epoch == _epoch) _update((s) => s.copyWith(ready: true));
    }
  }

  Future<void> _restore(int epoch) async {
    final prefs = const AWBotPrefs();
    final store = _ensureStore();
    final baseUrl = await store.readBaseUrl() ?? '';
    final allowWake = await prefs.read(awbotAllowWakeKey) != 'false';
    // 连接平台 turned off by hand stays off across launches.
    final linked = await prefs.read(awbotLinkedKey) != 'false';
    var signedIn = false;
    var modelSynced = false;
    try {
      signedIn = await store.readSessionToken() != null;
      modelSynced = await store.readGrantFingerprint() != null;
    } on Object {
      // A keystore that will not answer reads as 未登录 / 未配对, so the page can start over.
    }
    if (!ref.mounted || epoch != _epoch) return;
    if (baseUrl.isNotEmpty) {
      // Validate before touching the live transport: a stored address that no longer
      // passes normalizeBaseUrl (e.g. an old public http site) must not close the old
      // transport and then throw, which would silently drop the pairing.
      try {
        normalizeBaseUrl(baseUrl);
        _open(baseUrl);
      } on Object {
        debugPrint('[awbot] stored site address unusable, ignored');
      }
    }
    var paired = false;
    final pairer = _pairer;
    if (pairer != null) {
      try {
        paired = await pairer.restore();
      } on Object {
        // A keystore that will not answer leaves the page saying 未配对; pairing again works.
      }
    }
    var profile = PlatformProfile.empty;
    var signedInNow = signedIn && _api != null;
    if (signedInNow) {
      // Best effort: the stored session is only good while the account is.
      try {
        profile = await _api!.session();
      } on AWBotApiException catch (error) {
        if (error.unauthorized) {
          await pairer!.signOut();
          signedInNow = false;
        }
      }
    }
    if (!ref.mounted || epoch != _epoch) return;
    _update(
      (s) => s.copyWith(
        ready: true,
        baseUrl: baseUrl,
        signedIn: signedInNow,
        profile: profile,
        hasDeviceToken: paired,
        allowWake: allowWake,
        modelSynced: modelSynced,
      ),
    );
    if (paired && linked) await _startLink();
  }

  /// Points the phone at a site. Validates first, so a typo never replaces a working one.
  ///
  /// 换站点意味着 transport/api/pairer 整链重建（`HttpAWBotTransport.baseUrl` 是
  /// final），所以已绑定设备时禁止直接换站点——先解绑，再改地址。
  Future<void> setBaseUrl(String raw) async {
    final url = normalizeBaseUrl(raw).toString();
    if (state.hasDeviceToken && url != state.baseUrl) {
      // l10n:keep
      throw StateError('已绑定设备，请先解绑后再更换站点地址');
    }
    if (_transport != null && url == state.baseUrl) {
      // Same site as the live transport: nothing to rebuild, only make sure it stuck.
      await _ensureStore().writeBaseUrl(url);
      return;
    }
    _epoch++;
    await _teardownLink();
    await _ensureDeviceInfo();
    _open(url);
    final store = _ensureStore();
    await store.writeBaseUrl(url);
    // The old site's credentials mean nothing to the new one.
    await store.writeSessionToken(null);
    await store.writeHostToken(null);
    await store.writeGrantFingerprint(null);
    _update(
      (s) => s.copyWith(
        baseUrl: url,
        signedIn: false,
        profile: PlatformProfile.empty,
        desktopHost: '',
        link: const AWBotLinkState(status: AWBotLinkStatus.unpaired),
        modelSynced: false,
      ),
    );
  }

  /// Renumbers the link's own plumbing after a different site was chosen.
  void _open(String baseUrl) {
    _transport?.close();
    final transport = HttpAWBotTransport(baseUrl, timeout: const Duration(seconds: 15));
    // 局域网自托管开发服务器常用自签证书：仅当目标是 https 且主机为本机/私网时放宽证书校验。
    // 公网主机（含被解析到公网的 .local/.test）始终保持严格校验；明文 http 无 TLS，无需放宽。
    if (transport.base.isScheme('https') && isPrivateHost(transport.base.host)) {
      transport.allowInsecureCertificates();
    }
    _transport = transport;
    _api = AWBotApi(transport);
    _pairer = AWBotPairer(
      api: _api!,
      store: _ensureStore(),
      deviceInfo: {
        'platform': platform,
        'clientVersion': AppInfo.version,
        if (_deviceModel.isNotEmpty) 'model': _deviceModel,
      },
    );
  }

  /// 手输配对码：站点 + 平台生成的一次性码。成功后链路立即上线。
  ///
  /// The `awb_` device token goes straight into [AWBotVault] (secure storage) via
  /// `AWBotPairer.pairWithCode`; it never enters a log, a preference or a debug line.
  Future<void> pairWithCode(String site, String code) async {
    final url = normalizeBaseUrl(site).toString();
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Pairing code is empty');
    }
    if (state.hasDeviceToken) {
      // 重新配对即换绑：先把旧链路停稳（站点可以不同——旧令牌在下面的清理里作废）。
      await _link?.stop();
    }
    _epoch++;
    await _teardownLink();
    _open(url);
    final store = _ensureStore();
    await store.writeBaseUrl(url);
    // The old site's credentials mean nothing to the new pairing.
    await store.writeSessionToken(null);
    await store.writeHostToken(null);
    await store.writeGrantFingerprint(null);
    final outcome = await _pairer!.pairWithCode(trimmed);
    if (outcome == null) {
      // paired != true：平台没有接受这个码，交给页面显示「配对未完成」。
      throw StateError('Pairing code was not accepted');
    }
    _update(
      (s) => s.copyWith(
        ready: true,
        baseUrl: url,
        hasDeviceToken: true,
        desktopHost: '',
      ),
    );
    try {
      await const AWBotPrefs().write(awbotLinkedKey, 'true');
    } on Object {
      // 记不住总开关只影响下次启动是否自动上线，不影响本次配对。
    }
    unawaited(_startLink()); // 配对即上线，与原版体验一致。
  }

  /// 扫到平台的码，或扫到 AWBotDSH 的组合码：都只做平台配对。
  ///
  /// 组合码额外带主机信息，这里只取站点与配对码走同一条兑换；主机名仅作展示，
  /// 不触发任何电脑直连配对（Scope B 不在本仓）。
  Future<void> pairFromScan(String raw) async {
    final payload = AWBotPairPayload.parse(raw);
    await pairWithCode(payload.site, payload.code);
    if (payload.fromDesktop && payload.hostName.isNotEmpty && ref.mounted) {
      _update((s) => s.copyWith(desktopHost: payload.hostName));
    }
  }

  /// 暂停 / 继续 on the page. Pausing keeps the device token and is remembered.
  Future<void> setLinked(bool linked) async {
    if (linked) {
      if (!state.hasDeviceToken) return;
      await _startLink();
    } else {
      await _stopLink();
    }
    try {
      await const AWBotPrefs().write(awbotLinkedKey, '$linked');
    } on Object {
      // Not remembering the pause only means the next launch connects again.
    }
  }

  Future<void> setAllowWake(bool allowed) async {
    _link?.runner.allowWake = allowed;
    _update((s) => s.copyWith(allowWake: allowed));
    try {
      await const AWBotPrefs().write(awbotAllowWakeKey, '$allowed');
    } on Object {
      // Not remembering the switch only means it comes back on next launch.
    }
  }

  /// 断开连接: goes offline on the platform, drops the tokens and takes the granted
  /// model back out of the provider store.
  ///
  /// `link.unbind()` 会 best-effort 请求 /logout；远端失败（离线、超时、401）也必须
  /// 走完下面的本地清理——用户点了「解绑」之后绝不能再被后台心跳拉起。
  Future<void> unbind() async {
    _epoch++;
    final link = _link;
    if (link != null) {
      try {
        await link.unbind();
      } on Object {
        // unbind 内部已捕获 AWBotApiException；这里兜底其余异常，至少把循环停稳。
        try {
          await link.stop();
        } on Object {
          // dispose 还会再试一次；本地令牌随后无条件清除。
        }
      }
      await link.dispose();
    }
    await _linkChanges?.cancel();
    _linkChanges = null;
    _link = null;
    _transport?.close();
    _transport = null;
    final store = _store;
    if (store != null) {
      try {
        await store.writeHostToken(null);
        await store.writeSessionToken(null);
      } on Object {
        // 密钥库不可用：链路已停、内存态已清，下次启动同样读不回令牌。
      }
    }
    try {
      await const AWBotPrefs().write(awbotLinkedKey, null);
    } on Object {
      // 清不掉只影响下次启动的默认开关，不影响本次已断开的状态。
    }
    _update(
      (s) => s.copyWith(
        hasDeviceToken: false,
        signedIn: false,
        profile: PlatformProfile.empty,
        desktopHost: '',
        modelSynced: false,
        link: const AWBotLinkState(status: AWBotLinkStatus.unpaired),
      ),
    );
  }

  /// 停掉并丢弃当前链路（含 changes 订阅），让换站/换绑后的新链路从头组装。
  Future<void> _teardownLink() async {
    final link = _link;
    _link = null;
    await _linkChanges?.cancel();
    _linkChanges = null;
    if (link == null) return;
    try {
      await link.stop();
    } on Object {
      // 停不干净也由 dispose 收尾。
    }
    await link.dispose();
  }

  Future<void> _startLink() async {
    final api = _api;
    final store = _store;
    if (api == null || store == null) return;
    var link = _link;
    if (link == null) {
      final agent = _agent;
      link = AWBotLink(
        api: api,
        agent: agent,
        store: store,
        models: AWBotModelSync(
          writer: EngineModelWriter(ref, session: agent.session),
          store: store,
          displayName: appL10n.awbotProviderName,
          // 平台只发任务；用哪个模型由手机自己的模型设置决定。
          acceptGrants: false,
        ),
        platform: platform,
        clientVersion: AppInfo.version,
        // 电量/充电/网络 ride along in the caps the platform's device card reads.
        extraCaps: _foreground.deviceCaps,
      );
      link.runner.allowWake = state.allowWake;
      _link = link;
      _linkChanges = link.changes.listen(_onLink);
    }
    await link.start();
    _onLink(link.state);
  }

  Future<void> _stopLink() async {
    final link = _link;
    if (link == null) return;
    await link.stop();
    _onLink(link.state);
  }

  void _onLink(AWBotLinkState link) {
    if (!ref.mounted) return;
    final before = state.link;
    _update((s) => s.copyWith(link: link));
    _updateForeground(link);
    // Only when something that can change the model copy happened, not every heartbeat.
    if (before.status != link.status || before.reports.length != link.reports.length) {
      unawaited(_refreshModelState());
    }
  }

  /// The Android notification follows what the link is doing; on other platforms
  /// [AWBotForeground] does nothing.
  void _updateForeground(AWBotLinkState link) {
    final active =
        state.hasDeviceToken && link.status != AWBotLinkStatus.stopped && link.status != AWBotLinkStatus.unpaired;
    final text = !active
        ? ''
        : link.runningTitle.isNotEmpty
        ? appL10n.awbotRunning(link.runningTitle)
        : switch (link.status) {
            AWBotLinkStatus.online => appL10n.awbotStatusOnlineHint,
            AWBotLinkStatus.starting => appL10n.awbotStatusStarting,
            AWBotLinkStatus.retrying => appL10n.awbotStatusRetrying,
            _ => appL10n.awbotStatusOnline,
          };
    if (text == _shownForeground) return;
    _shownForeground = text;
    if (text.isEmpty) {
      unawaited(_foreground.hide());
    } else {
      unawaited(_foreground.show(title: appL10n.awbotTitle, text: text));
    }
  }

  Future<void> _refreshModelState() async {
    final store = _store;
    if (store == null) return;
    final synced = await store.readGrantFingerprint() != null;
    if (!ref.mounted) return;
    _update((s) => s.copyWith(modelSynced: synced));
  }

  void _update(AWBotUiState Function(AWBotUiState) change) {
    if (ref.mounted) state = change(state);
  }

  void _disposeAll() {
    unawaited(_linkChanges?.cancel());
    _linkChanges = null;
    unawaited(_link?.dispose());
    _link = null;
    unawaited(_foreground.hide());
    _transport?.close();
    _transport = null;
  }
}

final awbotProvider = NotifierProvider<AWBotController, AWBotUiState>(AWBotController.new);

/// [raw] 是不是 AWBot 平台的配对码——平台码或 AWBotDSH 组合码。
///
/// 只解析、不联网：扫码页据此决定交给哪条配对流程。认得出但不被平台接受的码仍由
/// [AWBotController.pairFromScan] 报错，不会因为兑换失败就换去另一条流程。
bool isAWBotPairingText(String raw) {
  try {
    AWBotPairPayload.parse(raw);
    return true;
  } on FormatException {
    return false;
  }
}
