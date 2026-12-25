// تولید کانفیگ Sing-box از لینک — برای ذخیره/فاز libbox
import 'dart:convert';

import 'package:flutter_v2ray_client/flutter_v2ray.dart';

class SingBoxBuilder {
  /// خروجی JSON Sing-box 1.8+ (minimal outbound از لینک)
  static Map<String, dynamic> fromUri(String uri) {
    final parsed = V2ray.parseFromURL(uri);
    final xray = jsonDecode(parsed.getFullConfiguration()) as Map<String, dynamic>;
    final outs = (xray['outbounds'] as List?) ?? const [];
    if (outs.isEmpty) {
      throw Exception('لینک نامعتبر برای Sing-box');
    }
    final main = Map<String, dynamic>.from(outs.first as Map);
    final tag = 'proxy';
    return {
      'log': {'level': 'info'},
      'inbounds': [
        {
          'type': 'tun',
          'tag': 'tun-in',
          'inet4_address': '172.19.0.1/30',
          'auto_route': true,
          'strict_route': true,
          'stack': 'system',
        }
      ],
      'outbounds': [
        {
          ..._mapOutbound(main),
          'tag': tag,
        },
        {'type': 'direct', 'tag': 'direct'},
        {'type': 'block', 'tag': 'block'},
      ],
      'route': {
        'auto_detect_interface': true,
        'final': tag,
      },
      '_meta': {
        'source': 'zeus',
        'xray_protocol': main['protocol'],
      },
    };
  }

  static Map<String, dynamic> _mapOutbound(Map<String, dynamic> x) {
    final proto = (x['protocol'] ?? '').toString();
    // نگاشت حداقلی — libbox بعداً کامل می‌شود
    return {
      'type': proto.isEmpty ? 'vless' : proto,
      'tag': 'proxy',
      'xray_raw': x,
    };
  }

  static String encode(String uri) => jsonEncode(fromUri(uri));
}
