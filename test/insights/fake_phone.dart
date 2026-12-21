// A fake phone for the Fuller insights download service. Shared by the PR 1
// service tests and the PR 2 screen tests. No network, no model.

import 'dart:async';

import 'package:courtside_i_q/backend/ondevice_ai/fuller_insights_service.dart';

const gb = 1024 * 1024 * 1024;

class FakePhone implements FullerInsightsPlatform {
  final store = <String, String>{};
  final files = <String>{};
  bool wifi = true;
  int? memory = 8 * gb;
  bool? isPremium = true;
  int premiumReads = 0;
  int downloads = 0;
  int unloads = 0;

  /// Completed by the test to end the download: a path, or an error.
  Completer<String>? pending;
  void Function(double)? progress;

  @override
  Future<String?> read(String key) async => store[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? store.remove(key) : store[key] = value;
  @override
  Future<String> download(void Function(double fraction) onProgress) {
    downloads++;
    progress = onProgress;
    return (pending = Completer<String>()).future;
  }

  @override
  void cancelDownload() {
    final p = pending;
    if (p != null && !p.isCompleted) {
      p.completeError(const FullerInsightsDownloadCancelled());
    }
  }

  @override
  Future<void> deleteModel() async => files.clear();
  @override
  Future<bool> fileExists(String path) async => files.contains(path);
  @override
  Future<bool> onWifi() async => wifi;
  @override
  Future<int?> memoryBytes() async => memory;
  @override
  Future<bool?> premium() async {
    premiumReads++;
    return isPremium;
  }

  @override
  Future<void> unloadModel() async => unloads++;

  void finish() {
    files.add('/m/model.gguf');
    pending!.complete('/m/model.gguf');
  }
}

