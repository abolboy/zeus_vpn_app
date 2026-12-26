// lib/core/updater.dart — بررسی نسخهٔ جدید از GitHub Releases
import 'package:dio/dio.dart';

import 'version.dart';

const int kBuildNumber = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
const String kRepo = 'abolboy/zeus_vpn_app';

class UpdateInfo {
  final int build;
  final String version;
  final String url;
  const UpdateInfo({required this.build, required this.version, required this.url});
}

/// 2.67.2 → [2,67,2]
List<int> _parseVer(String s) {
  final m = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(s);
  if (m == null) return const [0, 0, 0];
  return [
    int.tryParse(m.group(1)!) ?? 0,
    int.tryParse(m.group(2)!) ?? 0,
    int.tryParse(m.group(3)!) ?? 0,
  ];
}

int _cmpVer(String a, String b) {
  final pa = _parseVer(a);
  final pb = _parseVer(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

Future<UpdateInfo?> checkForUpdate(Dio dio) async {
  final opts = Options(
    headers: {'Accept': 'application/vnd.github+json'},
    responseType: ResponseType.json,
    receiveTimeout: const Duration(seconds: 12),
    sendTimeout: const Duration(seconds: 12),
    validateStatus: (s) => s != null && s < 500,
  );

  dynamic data;
  try {
    final latest = await dio.get<dynamic>(
      'https://api.github.com/repos/$kRepo/releases/latest',
      options: opts,
    );
    if (latest.statusCode == 200 && latest.data is Map) {
      data = latest.data;
    }
  } catch (_) {}

  if (data == null) {
    final listResp = await dio.get<dynamic>(
      'https://api.github.com/repos/$kRepo/releases',
      options: opts,
      queryParameters: const {'per_page': 8},
    );
    final list = listResp.data;
    if (list is! List || list.isEmpty) return null;
    data = list.first;
  }
  if (data is! Map) return null;

  final tag = (data['tag_name'] ?? '').toString(); // v2.67.2 یا build-84
  var remoteVer = '';
  final verFromTag = RegExp(r'v?(\d+\.\d+\.\d+)').firstMatch(tag);
  if (verFromTag != null) remoteVer = verFromTag.group(1)!;

  var build = 0;
  final buildM = RegExp(r'build-(\d+)').firstMatch(tag);
  if (buildM != null) build = int.tryParse(buildM.group(1)!) ?? 0;

  var url = (data['html_url'] ?? 'https://github.com/$kRepo/releases').toString();
  final assets = data['assets'];
  if (assets is List) {
    for (final a in assets) {
      if (a is! Map) continue;
      final name = (a['name'] ?? '').toString();
      if (name.endsWith('.apk') && (name.contains('arm64') || name.contains('universal'))) {
        url = (a['browser_download_url'] ?? url).toString();
        final v = RegExp(r'v?(\d+\.\d+\.\d+)').firstMatch(name);
        if (v != null) remoteVer = v.group(1)!;
        break;
      }
    }
    // fallback: any apk
    if (url.contains('/releases/') && !url.contains('.apk')) {
      for (final a in assets) {
        if (a is! Map) continue;
        final name = (a['name'] ?? '').toString();
        if (name.endsWith('.apk')) {
          url = (a['browser_download_url'] ?? url).toString();
          break;
        }
      }
    }
  }

  if (remoteVer.isEmpty) return null;

  // نسخهٔ فعلی از version.dart
  final local = kAppVersion;
  if (_cmpVer(remoteVer, local) <= 0) {
    // اگر build از environment آمده و تگ build-N دارد
    if (build > 0 && kBuildNumber > 0 && build <= kBuildNumber) return null;
    if (build == 0 || kBuildNumber <= 0) return null;
  }

  if (_cmpVer(remoteVer, local) <= 0 && !(build > kBuildNumber && kBuildNumber > 0)) {
    return null;
  }

  return UpdateInfo(
    build: build > 0 ? build : _parseVer(remoteVer).fold(0, (a, b) => a * 100 + b),
    version: remoteVer,
    url: url,
  );
}
