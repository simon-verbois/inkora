import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/release_information.dart';
import '../../../core/diagnostics/diagnostic_log.dart';
import '../../connection/application/session_controller.dart';
import '../data/apk_downloader.dart';
import '../data/apk_installer.dart';
import '../data/github_updater.dart';
import '../data/update_preferences_store.dart';

/// Set only by `scripts/build.sh apk --release --github-updates`, which the
/// GitHub release job uses. Every other build (development, F-Droid, a future
/// store build) leaves the whole update feature out of reach.
const _githubBuild = bool.fromEnvironment('INKORA_GITHUB_UPDATES');

/// Whether this installation updates itself from GitHub releases.
final githubUpdatesProvider = Provider<bool>(
  (ref) => _githubBuild && Platform.isAndroid,
);

/// The native download service: it keeps the APK coming, with a notification,
/// after the app is left.
final apkDownloaderProvider = Provider<ApkDownloader?>(
  (ref) => Platform.isAndroid ? const NativeApkDownloader() : null,
);

final githubUpdaterProvider = Provider<GithubUpdater>(
  (ref) => GithubUpdater(downloader: ref.watch(apkDownloaderProvider)),
);
final apkInstallerProvider = Provider<ApkInstaller>(
  (ref) => const ApkInstaller(),
);

/// The installed version, from the bundled VERSION file.
final installedVersionProvider = FutureProvider<String>(
  (ref) => ReleaseInformation.loadVersion(rootBundle),
  retry: (_, _) => null,
);

final updatePreferencesStoreProvider = Provider<Future<UpdatePreferencesStore>>(
  (ref) async => UpdatePreferencesStore(await ref.watch(databaseProvider)),
);

final updatePreferencesProvider = StreamProvider<UpdatePreferences>((
  ref,
) async* {
  yield* (await ref.watch(updatePreferencesStoreProvider)).watch();
}, retry: (_, _) => null);

enum UpdateStage {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  needsPermission,
  failed,
}

enum UpdateProblem { network, version, download, verify, install }

final class UpdateState {
  const UpdateState({
    this.stage = UpdateStage.idle,
    this.problem,
    this.release,
    this.progress,
  });
  final UpdateStage stage;
  final UpdateProblem? problem;
  final AppRelease? release;

  /// 0..1 while downloading, null when the size is not known.
  final double? progress;

  /// A newer release is known and can be installed.
  bool get hasUpdate =>
      release != null &&
      (stage == UpdateStage.available ||
          stage == UpdateStage.needsPermission ||
          stage == UpdateStage.downloading ||
          stage == UpdateStage.failed);
}

/// What the user sees about updates: checks GitHub for a newer release, and
/// downloads it and hands it to the system installer. One instance serves the
/// launch prompt and the About screen.
class UpdateController extends Notifier<UpdateState> {
  CancelToken? _cancel;

  @override
  UpdateState build() {
    // The app may have been left (even swiped away) while the service went on.
    final downloader = ref.read(apkDownloaderProvider);
    if (downloader != null && ref.read(githubUpdatesProvider)) {
      unawaited(Future(() => _rejoin(downloader)));
    }
    return const UpdateState();
  }

  /// Picks up a download the native service is still running from an earlier
  /// visit, so the screen shows its progress again. A finished one needs
  /// nothing: its file is reused when the user installs.
  Future<void> _rejoin(ApkDownloader downloader) async {
    if (!ref.mounted || state.stage != UpdateStage.idle) return;
    final String? version;
    try {
      version = await downloader.activeVersion();
    } on PlatformException catch (error) {
      DiagnosticLog.shared.warning(
        'update',
        'resume_unavailable',
        error: error,
      );
      return;
    } on MissingPluginException {
      return;
    }
    if (version == null || !ref.mounted) return;
    final release = await check(quiet: true);
    if (release?.version == version && ref.mounted) await install();
  }

  /// Looks for a newer release. A quiet check (at launch) leaves no trace when
  /// it fails, and never replaces a download in progress.
  Future<AppRelease?> check({bool quiet = false}) async {
    if (!ref.read(githubUpdatesProvider) ||
        state.stage == UpdateStage.checking ||
        state.stage == UpdateStage.downloading) {
      return null;
    }
    if (ref.read(installedVersionProvider).hasError) {
      ref.invalidate(installedVersionProvider);
    }
    state = const UpdateState(stage: UpdateStage.checking);
    UpdateState failure(UpdateProblem problem) => quiet
        ? const UpdateState()
        : UpdateState(stage: UpdateStage.failed, problem: problem);
    final int? current;
    try {
      current = versionCode(await ref.read(installedVersionProvider.future));
    } on Object catch (error) {
      DiagnosticLog.shared.warning(
        'update',
        'version_unavailable',
        error: error,
      );
      if (ref.mounted) state = failure(UpdateProblem.version);
      return null;
    }
    if (!ref.mounted) return null;
    if (current == null) {
      state = failure(UpdateProblem.version);
      return null;
    }
    try {
      final latest = await ref.read(githubUpdaterProvider).latest();
      if (!ref.mounted) return null;
      if (latest != null && latest.code > current) {
        state = UpdateState(stage: UpdateStage.available, release: latest);
        return latest;
      }
      state = const UpdateState(stage: UpdateStage.upToDate);
    } on UpdateException {
      if (ref.mounted) state = failure(UpdateProblem.network);
    }
    return null;
  }

  /// Downloads the release, then opens the system installer.
  Future<void> install({AppStrings? strings}) async {
    final target = state.release;
    if (!state.hasUpdate || target == null || _cancel != null) return;
    final cancel = _cancel = CancelToken();
    UpdateState downloading(double? progress) => UpdateState(
      stage: UpdateStage.downloading,
      release: target,
      progress: progress,
    );
    UpdateState stopped(UpdateStage stage, [UpdateProblem? problem]) =>
        UpdateState(stage: stage, problem: problem, release: target);
    state = downloading(0);
    var problem = UpdateProblem.download;
    try {
      final file = await ref
          .read(githubUpdaterProvider)
          .download(
            target,
            cancel: cancel,
            text: UpdateNotificationText.of(
              strings ?? AppStrings('en'),
              target.version,
            ),
            onProgress: (received, total) {
              if (ref.mounted) {
                state = downloading(total > 0 ? received / total : null);
              }
            },
          );
      if (!ref.mounted) return;
      if (cancel.isCancelled) {
        state = stopped(UpdateStage.available);
        return;
      }
      problem = UpdateProblem.install;
      final started = await ref.read(apkInstallerProvider).install(file);
      if (!ref.mounted) return;
      state = stopped(
        started ? UpdateStage.available : UpdateStage.needsPermission,
      );
    } on UpdateException catch (error) {
      if (!ref.mounted) return;
      state = switch (error.message) {
        'cancelled' => stopped(UpdateStage.available),
        'verify' => stopped(UpdateStage.failed, UpdateProblem.verify),
        _ => stopped(UpdateStage.failed, UpdateProblem.network),
      };
    } on FileSystemException catch (error) {
      DiagnosticLog.shared.warning('update', 'file_unavailable', error: error);
      if (ref.mounted) state = stopped(UpdateStage.failed, problem);
    } on PlatformException catch (error) {
      DiagnosticLog.shared.warning(
        'update',
        'platform_unavailable',
        error: error,
      );
      if (ref.mounted) state = stopped(UpdateStage.failed, problem);
    } on MissingPluginException {
      if (ref.mounted) state = stopped(UpdateStage.failed, problem);
    } finally {
      _cancel = null;
    }
  }

  void cancel() => _cancel?.cancel();
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);

/// Remembers that the launch check already ran in this process.
final class LaunchCheckGuard {
  bool done = false;
}

final launchCheckGuardProvider = Provider<LaunchCheckGuard>(
  (ref) => LaunchCheckGuard(),
);

/// At launch: looks for a newer release unless the user turned it off, and
/// returns it only the first time that version is found. The caller shows the
/// prompt.
Future<AppRelease?> findReleaseToOffer(ProviderContainer ref) async {
  final guard = ref.read(launchCheckGuardProvider);
  if (guard.done || !ref.read(githubUpdatesProvider)) return null;
  guard.done = true;
  try {
    final store = await ref.read(updatePreferencesStoreProvider);
    if (!(await store.read()).checkAtLaunch) return null;
    final release = await ref
        .read(updateControllerProvider.notifier)
        .check(quiet: true);
    if (release == null) return null;
    if ((await store.read()).promptedVersion == release.version) return null;
    await store.update((p) => p.copyWith(promptedVersion: release.version));
    return release;
  } catch (_) {
    // A launch check never interrupts the app.
    return null;
  }
}
