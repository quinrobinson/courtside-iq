// Fuller insights - the download and the phone checks. PR 1 (no screens).
// Rules: lib/courtside_iq/insights/fuller_insights.dart.
//
// One object, [FullerInsightsService.instance], that the Menu row, the sheets
// (PR 2) and the insight engine all read:
//   - is the model Off, Downloading, Paused or On, and how far along
//   - is this phone offered the download
//   - who writes the next insight
//
// Everything that touches the phone sits behind [FullerInsightsPlatform], so
// the service is tested with a fake and no network.
//
// WHERE THE MODEL FILE LIVES. It is 3 GB and can be downloaded again, so it
// must never go into the phone's backup:
//   iOS      Application Support/models, marked "do not back up".
//   Android  <app data>/no_backup/models, which Android never backs up. Left
//            in the normal files folder it would push the app past Android's
//            25 MB backup limit and the parent's games would stop being
//            backed up at all.

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '/courtside_iq/insights/fuller_insights.dart';
import '/features/home/entitlement_status.dart';
import 'gemma_ai.dart';

/// Developer switch, off in every store build. With
///   --dart-define=FULLER_INSIGHTS_DEV=true
/// the phone is treated as Premium, the download starts by itself, and the
/// downloaded model writes even on a phone that has a built-in one. It exists
/// because PR 1 has no screens, and because the test iPhone has Apple's model.
const bool kFullerInsightsDev = bool.fromEnvironment('FULLER_INSIGHTS_DEV');

const _kState = 'fuller_insights_state';
const _kPath = 'fuller_insights_path';
const _kPremium = 'fuller_insights_last_premium';
const _kOfferShown = 'fuller_insights_offer_shown';

/// Thrown by [FullerInsightsPlatform.download] when the download was stopped
/// on purpose (the parent removed it), as opposed to failing.
class FullerInsightsDownloadCancelled implements Exception {
  const FullerInsightsDownloadCancelled();
}

/// Everything the service needs from the phone.
abstract class FullerInsightsPlatform {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);

  /// Downloads the model, carrying on from a partial file, and returns where
  /// it is. [onProgress] gets 0 to 1. Throws
  /// [FullerInsightsDownloadCancelled] after [cancelDownload].
  Future<String> download(void Function(double fraction) onProgress);
  void cancelDownload();

  /// Deletes the model and any partial download.
  Future<void> deleteModel();
  Future<bool> fileExists(String path);
  Future<bool> onWifi();

  /// The phone's memory in bytes, or null if it will not say.
  Future<int?> memoryBytes();

  /// Premium right now, or null when the store could not be reached.
  Future<bool?> premium();

  /// Lets go of the loaded model, so its file can be deleted.
  Future<void> unloadModel();
}

class FullerInsightsService extends ChangeNotifier {
  FullerInsightsService(this._platform, {this.dev = kFullerInsightsDev});

  static final FullerInsightsService instance = FullerInsightsService(
    AppFullerInsightsPlatform(),
  );

  final FullerInsightsPlatform _platform;
  final bool dev;

  FullerInsightsState _state = FullerInsightsState.off;
  double _progress = 0;
  String? _modelPath;
  bool _loaded = false;
  Future<void>? _running;

  FullerInsightsState get state => _state;

  /// 0 to 1 while Downloading or Paused.
  double get progress => _progress;

  /// Where the model file is, or null unless the state is On.
  String? get modelPath => _state == FullerInsightsState.on ? _modelPath : null;

  /// Reads the saved state at launch and carries on a download that was cut
  /// short by the app closing, on Wi-Fi only. Safe to call more than once.
  Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    final saved =
        FullerInsightsState.values.asNameMap()[await _platform.read(_kState)] ??
        FullerInsightsState.off;
    final path = await _platform.read(_kPath);
    final present = path != null && await _platform.fileExists(path);
    // Only ask about Wi-Fi when the answer matters.
    final wifi = saved == FullerInsightsState.downloading
        ? await _platform.onWifi()
        : false;
    _modelPath = present ? path : null;
    await _set(
      stateOnLaunch(saved: saved, modelFilePresent: present, onWifi: wifi),
    );
    if (_state == FullerInsightsState.downloading ||
        (dev && _state != FullerInsightsState.on)) {
      unawaited(start());
    }
  }

  /// Starts or resumes the download. The caller has already dealt with the
  /// "not on Wi-Fi" question. Completes when the download ends, either way:
  /// On when it finished, Paused when it failed, Off when it was removed.
  Future<void> start() {
    if (_state == FullerInsightsState.on) return Future.value();
    return _running ??= _download().whenComplete(() => _running = null);
  }

  Future<void> _download() async {
    await _set(FullerInsightsState.downloading);
    var lastPercent = -1;
    try {
      final path = await _platform.download((f) {
        final percent = (f * 100).floor();
        if (percent == lastPercent) return;
        lastPercent = percent;
        _progress = f.clamp(0, 1).toDouble();
        notifyListeners();
      });
      _modelPath = path;
      _progress = 1;
      await _platform.write(_kPath, path);
      await _set(FullerInsightsState.on);
    } on FullerInsightsDownloadCancelled {
      // remove() owns the state from here.
    } catch (e) {
      debugPrint('Fuller insights download stopped: $e');
      // Whatever arrived is kept on the phone; start() picks it up.
      await _set(FullerInsightsState.paused);
    }
  }

  /// Removes the model and frees the space. Also stops a download.
  Future<void> remove() async {
    _platform.cancelDownload();
    await _running;
    await _platform.unloadModel();
    await _platform.deleteModel();
    _modelPath = null;
    _progress = 0;
    await _platform.write(_kPath, null);
    await _set(FullerInsightsState.off);
  }

  /// Premium right now. When the store can't be reached (a gym with no
  /// signal), the last answer it gave stands.
  Future<bool> premium() async {
    if (dev) return true;
    final now = await _platform.premium();
    if (now != null) {
      await _platform.write(_kPremium, '$now');
      return now;
    }
    return await _platform.read(_kPremium) == 'true';
  }

  /// The after-game offer has been shown (PR 3). It is never shown again on
  /// its own, whatever the parent chose; the Menu row stays.
  Future<bool> offerShown() async => await _platform.read(_kOfferShown) == 'true';
  Future<void> markOfferShown() => _platform.write(_kOfferShown, 'true');

  /// On Wi-Fi now. The Menu asks before a 3.1 GB download on mobile data.
  Future<bool> onWifi() => _platform.onWifi();

  /// Whether this phone is offered the download at all.
  Future<bool> offered({required bool builtInAvailable}) async =>
      fullerInsightsOffered(
        memoryBytes: await _platform.memoryBytes(),
        builtInAvailable: !dev && builtInAvailable,
      );

  /// Who writes the next insight.
  Future<InsightWriter> chooseWriter({required bool builtInAvailable}) async {
    await init();
    // Don't ask the store unless the answer could change anything.
    final couldUse = _state == FullerInsightsState.on && _modelPath != null;
    return chooseInsightWriter(
      builtInAvailable: !dev && builtInAvailable,
      premium: couldUse && await premium(),
      state: couldUse ? _state : FullerInsightsState.off,
    );
  }

  Future<void> _set(FullerInsightsState next) async {
    _state = next;
    await _platform.write(_kState, next.name);
    notifyListeners();
  }
}

/// The one downloaded-model writer the app uses.
final GemmaWriter appGemmaWriter = GemmaWriter(
  modelPath: () => FullerInsightsService.instance.modelPath,
);

/// The real phone.
class AppFullerInsightsPlatform implements FullerInsightsPlatform {
  static const _channel = MethodChannel('courtside_iq/ondevice_ai');

  ModelDownloadCancelToken? _cancel;

  Future<String> _modelsDir() async {
    final support = await getApplicationSupportDirectory();
    final path = Platform.isAndroid
        ? '${support.parent.path}/no_backup/models'
        : '${support.path}/models';
    await Directory(path).create(recursive: true);
    if (Platform.isIOS) {
      try {
        await _channel.invokeMethod<bool>('excludeFromBackup', {'path': path});
      } catch (e) {
        debugPrint('Could not mark the model folder as not backed up: $e');
      }
    }
    return path;
  }

  @override
  Future<String?> read(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String key, String? value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }

  @override
  Future<String> download(void Function(double fraction) onProgress) async {
    final token = _cancel = ModelDownloadCancelToken();
    try {
      // Not const: the analyzer sees the package's web stub, which is const,
      // but the phone build uses the real one, which is not.
      // ignore: prefer_const_constructors
      final entry = await DefaultModelDownloadManager().ensureModel(
        ModelSource.huggingFace(
          repoId: kFullerInsightsRepo,
          filePath: kFullerInsightsFile,
          revision: kFullerInsightsRevision,
        ),
        options: ModelLoadOptions(
          cacheDirectory: await _modelsDir(),
          sha256: kFullerInsightsSha256,
          cancelToken: token,
        ),
        onProgress: (p) {
          final f = p.fraction ?? p.receivedBytes / kFullerInsightsBytes;
          onProgress(f.clamp(0, 1).toDouble());
        },
      );
      return entry.filePath;
    } catch (_) {
      if (token.isCancelled) throw const FullerInsightsDownloadCancelled();
      rethrow;
    } finally {
      _cancel = null;
    }
  }

  @override
  void cancelDownload() => _cancel?.cancel();

  @override
  Future<void> deleteModel() async {
    final dir = Directory(await _modelsDir());
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  Future<bool> fileExists(String path) => File(path).exists();

  @override
  Future<bool> onWifi() async {
    final results = await Connectivity().checkConnectivity();
    return results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
  }

  @override
  Future<int?> memoryBytes() async {
    try {
      if (Platform.isAndroid) {
        return parseMemTotalBytes(await File('/proc/meminfo').readAsString());
      }
      return await _channel.invokeMethod<int>('memoryBytes');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool?> premium() async {
    final status = await tryFetchEntitlementStatus();
    return status == null ? null : status == EntitlementStatus.premium;
  }

  @override
  Future<void> unloadModel() => appGemmaWriter.unload();
}
