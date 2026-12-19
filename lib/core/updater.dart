// lib/core/updater.dart — بررسی نسخهٔ جدید از GitHub Releases
import 'package:dio/dio.dart';

const int kBuildNumber = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
const String kRepo = 'abolboy/zeus_vpn_app';

class UpdateInfo {
  final int build;
  final String version;
  final String url;
  const UpdateInfo({required this.build, required this.version, required this.url});
}

Future<UpdateInfo?> checkForUpdate(Dio dio) async {
  if (kBuildNumber <= 0) return null;
  final opts = Options(
    headers: {'Accept': 'application/vnd.github+json'},
    responseType: ResponseType.json,
    receiveTimeout: const Duration(seconds: 12),
    sendTimeout: const Duration(seconds: 12),
    validateStatus: (s) => s != null && s < 500,
  );

  dynamic data;
  final latest = await dio.get<dynamic>(
    'https://api.github.com/repos/$kRepo/releases/latest',
    options: opts,
  );
  if (latest.statusCode == 200 && latest.data is Map) {
    data = latest.data;
  } else {
    final listResp = await dio.get<dynamic>(
      'https://api.github.com/repos/$kRepo/releases',
      options: opts,
      queryParameters: const {'per_page': 5},
    );
    final list = listResp.data;
    if (list is! List || list.isEmpty) return null;
    data = list.first;
  }
  if (data is! Map) return null;

  final tag = (data['tag_name'] ?? '').toString();
  final m = RegExp(r'build-(\d+)').firstMatch(tag);
  if (m == null) return null;
  final build = int.tryParse(m.group(1)!) ?? 0;
  if (build <= kBuildNumber) return null;

  var url = (data['html_url'] ?? 'https://github.com/$kRepo/releases').toString();
  var version = '';
  final assets = data['assets'];
  if (assets is List) {
    for (final a in assets) {
      if (a is! Map) continue;
      final name = (a['name'] ?? '').toString();
      if (name.contains('arm64')) {
        url = (a['browser_download_url'] ?? url).toString();
        final v = RegExp(r'v(\d+\.\d+\.\d+)').firstMatch(name);
        if (v != null) version = v.group(1)!;
        break;
      }
    }
  }
  return UpdateInfo(build: build, version: version, url: url);
}
