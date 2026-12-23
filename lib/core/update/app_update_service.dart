import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/gate/internet_gate.dart';
import '../../features/portal/spec_card_share.dart';
import '../legal.dart';
import '../providers.dart';
import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// State of an in-app Play Store update lifecycle.
enum AppUpdatePhase {
  idle,
  available,
  downloading,
  downloaded,
  installing,
  failed,
}

/// Snapshot of Play Core's [AppUpdateInfo] returned over `snapspec/update`.
class PlayUpdateInfo {
  static const int statusDownloaded = 11;
  static const int statusDownloading = 2;
  static const int statusInstalling = 3;
  static const int statusInstalled = 4;
  static const int statusFailed = 5;
  static const int statusCanceled = 6;

  final bool playAvailable;
  final bool available;
  final bool developerTriggeredInProgress;
  final bool immediateAllowed;
  final bool flexibleAllowed;
  final int installStatus;
  final int? availableVersionCode;
  final int updatePriority;
  final int? stalenessDays;

  const PlayUpdateInfo({
    required this.playAvailable,
    required this.available,
    this.developerTriggeredInProgress = false,
    this.immediateAllowed = false,
    this.flexibleAllowed = false,
    this.installStatus = 0,
    this.availableVersionCode,
    this.updatePriority = 0,
    this.stalenessDays,
  });

  static const PlayUpdateInfo unavailable = PlayUpdateInfo(
    playAvailable: false,
    available: false,
  );

  bool get isDownloaded => installStatus == statusDownloaded;

  /// Use Play's blocking immediate flow when Play Console marks a release
  /// high-priority (>= 4) or an immediate update was already started.
  bool get shouldUseImmediate =>
      immediateAllowed &&
      (developerTriggeredInProgress || (available && updatePriority >= 4));

  factory PlayUpdateInfo.fromMap(Map<Object?, Object?> raw) {
    int? asInt(Object? v) => v is num ? v.toInt() : null;
    return PlayUpdateInfo(
      playAvailable: raw['playAvailable'] == true,
      available: raw['available'] == true,
      developerTriggeredInProgress: raw['developerTriggeredInProgress'] == true,
      immediateAllowed: raw['immediateAllowed'] == true,
      flexibleAllowed: raw['flexibleAllowed'] == true,
      installStatus: asInt(raw['installStatus']) ?? 0,
      availableVersionCode: asInt(raw['availableVersionCode']),
      updatePriority: asInt(raw['updatePriority']) ?? 0,
      stalenessDays: asInt(raw['stalenessDays']),
    );
  }
}

/// Abstracts Google Play In-App Updates so production calls Android's Play Core
/// while unit/widget tests can supply deterministic fakes without platform IPC.
abstract class AppUpdateService {
  Stream<AppUpdatePhase> get statusStream;
  Future<PlayUpdateInfo> checkForUpdate();
  Future<bool> startImmediateUpdate();
  Future<bool> startFlexibleUpdate();
  Future<bool> completeUpdate();
}

/// Safe no-op implementation for non-Android targets or offline tests.
class NoopAppUpdateService implements AppUpdateService {
  const NoopAppUpdateService();

  @override
  Stream<AppUpdatePhase> get statusStream => const Stream.empty();

  @override
  Future<PlayUpdateInfo> checkForUpdate() async => PlayUpdateInfo.unavailable;

  @override
  Future<bool> startImmediateUpdate() async => false;

  @override
  Future<bool> startFlexibleUpdate() async => false;

  @override
  Future<bool> completeUpdate() async => false;
}

/// Android Play Core bridge over `"snapspec/update"`.
class MethodChannelAppUpdateService implements AppUpdateService {
  static const MethodChannel _channel = MethodChannel('snapspec/update');

  final StreamController<AppUpdatePhase> _status =
      StreamController<AppUpdatePhase>.broadcast();
  bool _handlerBound = false;

  void _ensureHandler() {
    if (_handlerBound) return;
    _handlerBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onInstallStatus' && call.arguments is Map) {
        final raw = Map<Object?, Object?>.from(call.arguments as Map);
        final status = (raw['status'] as num?)?.toInt() ?? 0;
        _status.add(_phaseFromStatus(status));
      }
    });
  }

  static AppUpdatePhase _phaseFromStatus(int status) {
    switch (status) {
      case PlayUpdateInfo.statusDownloading:
        return AppUpdatePhase.downloading;
      case PlayUpdateInfo.statusDownloaded:
        return AppUpdatePhase.downloaded;
      case PlayUpdateInfo.statusInstalling:
      case PlayUpdateInfo.statusInstalled:
        return AppUpdatePhase.installing;
      case PlayUpdateInfo.statusFailed:
      case PlayUpdateInfo.statusCanceled:
        return AppUpdatePhase.failed;
      default:
        return AppUpdatePhase.idle;
    }
  }

  bool get _supported =>
      Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Stream<AppUpdatePhase> get statusStream {
    if (_supported) _ensureHandler();
    return _status.stream;
  }

  @override
  Future<PlayUpdateInfo> checkForUpdate() async {
    if (!_supported) return PlayUpdateInfo.unavailable;
    _ensureHandler();
    try {
      final raw =
          await _channel.invokeMethod<Map<Object?, Object?>>('checkUpdate');
      if (raw == null) return PlayUpdateInfo.unavailable;
      return PlayUpdateInfo.fromMap(raw);
    } on MissingPluginException {
      return PlayUpdateInfo.unavailable;
    } on PlatformException {
      return PlayUpdateInfo.unavailable;
    }
  }

  @override
  Future<bool> startImmediateUpdate() async {
    if (!_supported) return false;
    _ensureHandler();
    try {
      return (await _channel.invokeMethod<bool>('startImmediateUpdate')) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> startFlexibleUpdate() async {
    if (!_supported) return false;
    _ensureHandler();
    try {
      return (await _channel.invokeMethod<bool>('startFlexibleUpdate')) == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> completeUpdate() async {
    if (!_supported) return false;
    _ensureHandler();
    try {
      return (await _channel.invokeMethod<bool>('completeUpdate')) == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

final appUpdateServiceProvider =
    Provider<AppUpdateService>((ref) => MethodChannelAppUpdateService());

/// In-app dialog prompting users to install a new Play Store release.
class AppUpdateDialog extends StatelessWidget {
  final PlayUpdateInfo info;

  const AppUpdateDialog({super.key, required this.info});

  static Future<bool?> show(BuildContext context, PlayUpdateInfo info) =>
      showDialog<bool>(
        context: context,
        builder: (_) => AppUpdateDialog(info: info),
      );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AlertDialog(
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(borderRadius: Radii.xlAll),
      title: Row(
        children: [
          Icon(Icons.system_update_outlined, color: c.primary),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              'Update available',
              style: AppText.section.copyWith(color: c.ink),
            ),
          ),
        ],
      ),
      content: Text(
        'A newer version of SnapSpec is on Google Play with updated form specs, fixes, and offline improvements.',
        style: AppText.body.copyWith(color: c.mutedInk),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Later'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: c.primary,
            foregroundColor: c.onPrimary,
            minimumSize: const Size(48, 48),
          ),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Update now'),
        ),
      ],
    );
  }
}

/// Coordinates Play Store update checks, dialogs, flexible download status,
/// and install completion prompts without blocking offline usage.
class AppUpdateCoordinator {
  AppUpdateCoordinator._();

  /// Minimum interval between automatic resume update checks.
  static const Duration autoCheckCooldown = Duration(hours: 6);

  /// Wired to `MaterialApp.scaffoldMessengerKey` so download-complete restart
  /// prompts survive caller route disposal (for example when triggered from
  /// Settings and the user leaves Settings while downloading).
  static GlobalKey<ScaffoldMessengerState>? defaultMessengerKey;

  /// Injectable clock for deterministic cooldown tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static bool _checking = false;
  static bool _promptOpen = false;
  static bool _downloadActive = false;
  static DateTime? _lastAutoCheckAt;
  static StreamSubscription<AppUpdatePhase>? _sub;
  static AppUpdateService? _boundService;

  @visibleForTesting
  static void resetForTest() {
    _checking = false;
    _promptOpen = false;
    _downloadActive = false;
    _lastAutoCheckAt = null;
    _sub?.cancel();
    _sub = null;
    _boundService = null;
    clock = DateTime.now;
  }

  static ScaffoldMessengerState? _messengerFor({
    BuildContext? context,
    ScaffoldMessengerState? fallback,
  }) {
    final global = defaultMessengerKey?.currentState;
    if (global != null) return global;
    if (context != null && context.mounted) {
      return ScaffoldMessenger.maybeOf(context);
    }
    if (fallback != null && fallback.mounted) return fallback;
    return null;
  }

  static void _attachStatusListener(
    ScaffoldMessengerState? fallbackMessenger,
    AppUpdateService service,
  ) {
    if (_sub != null && identical(_boundService, service)) return;
    _sub?.cancel();
    _boundService = service;
    _sub = service.statusStream.listen((phase) {
      if (phase == AppUpdatePhase.downloading ||
          phase == AppUpdatePhase.installing) {
        _downloadActive = true;
        return;
      }
      if (phase == AppUpdatePhase.failed) {
        _downloadActive = false;
        return;
      }
      if (phase == AppUpdatePhase.downloaded) {
        _downloadActive = false;
        _showRestartSnack(null, service, fallback: fallbackMessenger);
      }
    });
  }

  static void disposeListener() {
    _sub?.cancel();
    _sub = null;
    _boundService = null;
    _downloadActive = false;
  }

  static void _showRestartSnack(
    BuildContext? context,
    AppUpdateService service, {
    ScaffoldMessengerState? fallback,
  }) {
    final messenger = _messengerFor(context: context, fallback: fallback);
    if (messenger == null) return;
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 12),
        behavior: SnackBarBehavior.floating,
        content: const Text('SnapSpec update ready to install.'),
        action: SnackBarAction(
          label: 'Restart',
          onPressed: () => service.completeUpdate(),
        ),
      ),
    );
  }

  /// Checks Play Store update availability and prompts cleanly when an update
  /// is ready, downloaded, or (for high-priority releases) immediate.
  ///
  /// When [userInitiated] is false, this waits for [settingsRestoredProvider]
  /// so previously dismissed update versions are never re-prompted on cold
  /// start. When [onlyIfStale] is true (used on app resume), checks are
  /// throttled by [autoCheckCooldown] and skipped while another route covers
  /// the caller.
  static Future<void> checkAndPrompt(
    BuildContext context,
    WidgetRef ref, {
    bool userInitiated = false,
    bool onlyIfStale = false,
  }) async {
    if (_checking || !context.mounted) return;
    if (!userInitiated) {
      if (!ref.read(settingsRestoredProvider)) return;
      final route = ModalRoute.of(context);
      if (onlyIfStale && route != null && !route.isCurrent) return;
      final last = _lastAutoCheckAt;
      if (onlyIfStale &&
          !_downloadActive &&
          last != null &&
          clock().difference(last) < autoCheckCooldown) {
        return;
      }
    }
    _checking = true;
    try {
      final service = ref.read(appUpdateServiceProvider);
      final fallbackMessenger = ScaffoldMessenger.maybeOf(context);
      _attachStatusListener(fallbackMessenger, service);
      if (!userInitiated) {
        _lastAutoCheckAt = clock();
      }
      final info = await service.checkForUpdate();
      if (!context.mounted) return;

      if (info.isDownloaded) {
        _downloadActive = false;
        _showRestartSnack(context, service);
        return;
      }

      if (info.shouldUseImmediate) {
        await service.startImmediateUpdate();
        return;
      }

      if (!info.available) {
        if (userInitiated) {
          final messenger = _messengerFor(context: context);
          messenger?.showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text(
                info.playAvailable
                    ? 'SnapSpec is up to date.'
                    : 'Play Store update status is unavailable right now.',
              ),
              action: info.playAvailable
                  ? null
                  : SnackBarAction(
                      label: 'Play Store',
                      onPressed: () =>
                          Legal.open(context, SpecCardShare.playStoreUrl),
                    ),
            ),
          );
        }
        return;
      }

      final dismissed = ref.read(dismissedUpdateVersionProvider);
      if (!userInitiated &&
          dismissed != null &&
          info.availableVersionCode != null &&
          dismissed == info.availableVersionCode) {
        return;
      }

      if (!userInitiated &&
          ModalRoute.of(context) != null &&
          !ModalRoute.of(context)!.isCurrent) {
        return;
      }

      if (_promptOpen) return;
      _promptOpen = true;
      bool? accepted;
      try {
        accepted = await AppUpdateDialog.show(context, info);
      } finally {
        _promptOpen = false;
      }
      if (!context.mounted) return;

      if (accepted != true) {
        if (info.availableVersionCode != null) {
          ref.read(dismissedUpdateVersionProvider.notifier).state =
              info.availableVersionCode;
        }
        return;
      }

      if (info.flexibleAllowed) {
        final started = await service.startFlexibleUpdate();
        if (started) {
          _downloadActive = true;
          _messengerFor(context: context.mounted ? context : null)
              ?.showSnackBar(
            const SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text('Downloading update in the background…'),
            ),
          );
        }
      } else {
        await Legal.open(context, SpecCardShare.playStoreUrl);
      }
    } finally {
      _checking = false;
    }
  }
}
