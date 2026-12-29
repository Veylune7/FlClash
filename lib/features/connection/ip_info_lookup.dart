import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

class IpDetails {
  final String? region;
  final String? city;
  final String? asn;
  final String? isp;

  const IpDetails({this.region, this.city, this.asn, this.isp});

  /// Reads what the Core keeps of an address, whose ASN may carry the
  /// organization after the number.
  factory IpDetails.known(List<String> geoIp, String asn) {
    final match = _knownAsn.firstMatch(asn.trim());
    final codes = [for (final code in geoIp) ?_text(code)?.toUpperCase()];
    return IpDetails(
      region: codes.isEmpty ? null : codes.join(' '),
      asn: match == null ? _text(asn) : _asn(match.group(1)),
      isp: match == null ? null : _text(match.group(2)),
    );
  }

  IpDetails orElse(IpDetails other) => IpDetails(
    region: region ?? other.region,
    city: city ?? other.city,
    asn: asn ?? other.asn,
    isp: isp ?? other.isp,
  );

  bool get isEmpty =>
      region == null && city == null && asn == null && isp == null;
}

final _knownAsn = RegExp(r'^(?:AS)?(\d+)\s*(.*)$', caseSensitive: false);
final _asnNumber = RegExp(r'^(?:AS)?(\d+)', caseSensitive: false);
final _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
final _ipv6 = RegExp(r'^[0-9A-Fa-f:.]+$');

InternetAddress? _parse(String ip) {
  final shaped = ip.contains(':') ? _ipv6.hasMatch(ip) : _ipv4.hasMatch(ip);
  return shaped ? InternetAddress.tryParse(ip) : null;
}

/// The bare address of [endpoint], which may end in a port; null for a name.
String? ipOfEndpoint(String endpoint) {
  if (_parse(endpoint) != null) return endpoint;
  final cut = endpoint.lastIndexOf(':');
  if (cut < 0) return null;
  var host = endpoint.substring(0, cut);
  final bracketed = host.startsWith('[') && host.endsWith(']');
  if (bracketed) {
    host = host.substring(1, host.length - 1);
  } else if (host.contains(':')) {
    return null;
  }
  return _parse(host) == null ? null : host;
}

bool _isPublicV4(List<int> b) {
  final (x, y) = (b[0], b[1]);
  return !(x == 0 ||
      x == 10 ||
      x == 127 ||
      x >= 224 ||
      (x == 100 && y >= 64 && y < 128) ||
      (x == 169 && y == 254) ||
      (x == 172 && y >= 16 && y < 32) ||
      (x == 192 && y == 0 && b[2] == 0) ||
      (x == 192 && y == 168) ||
      (x == 198 && (y == 18 || y == 19)));
}

bool isPublicIp(String ip) {
  final bytes = _parse(ip)?.rawAddress;
  if (bytes == null) return false;
  if (bytes.length == 4) return _isPublicV4(bytes);
  final mapped =
      bytes.take(10).every((b) => b == 0) &&
      bytes[10] == 255 &&
      bytes[11] == 255;
  if (mapped) return _isPublicV4(bytes.sublist(12));
  return bytes[0] & 0xE0 == 0x20;
}

String? _text(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

String? _asn(Object? value) {
  final digits = switch (value) {
    final int number => '$number',
    final String text => _asnNumber.firstMatch(text.trim())?.group(1),
    _ => null,
  };
  return digits == null || digits == '0' ? null : 'AS$digits';
}

String? _region(Object? name, Object? code) {
  final country = _text(name);
  final short = _text(code)?.toUpperCase();
  if (country == null || short == null) return country ?? short;
  return '$country ($short)';
}

Map<Object?, Object?> _object(Object? value) => value is Map ? value : const {};

IpDetails? _fromIpQuery(Map<Object?, Object?> json) {
  final location = _object(json['location']);
  final isp = _object(json['isp']);
  return IpDetails(
    region: _region(location['country'], location['country_code']),
    city: _text(location['city']),
    asn: _asn(isp['asn']),
    isp: _text(isp['isp']) ?? _text(isp['org']),
  );
}

IpDetails? _fromIpWhoIs(Map<Object?, Object?> json) {
  if (json['success'] != true) return null;
  final connection = _object(json['connection']);
  return IpDetails(
    region: _region(json['country'], json['country_code']),
    city: _text(json['city']),
    asn: _asn(connection['asn']),
    isp: _text(connection['isp']) ?? _text(connection['org']),
  );
}

typedef IpInfoFetch = Future<String> Function(Uri uri);

class IpInfoSource {
  final Uri Function(String ip) uriOf;
  final IpDetails? Function(Map<Object?, Object?> json) parse;

  const IpInfoSource(this.uriOf, this.parse);
}

/// Both already serve the app's outbound IP and IP quality lookups.
final ipInfoDetailSources = [
  IpInfoSource(
    (ip) => Uri.parse('https://api.ipquery.io/$ip?format=json'),
    _fromIpQuery,
  ),
  IpInfoSource((ip) => Uri.parse('https://ipwho.is/$ip'), _fromIpWhoIs),
];

/// Looks public addresses up one source at a time and keeps the answers for
/// the session; an address is all a request carries.
class IpInfoLookup {
  IpInfoLookup(
    this._fetch, {
    this.maxAge = const Duration(hours: 1),
    this.capacity = 256,
    this.now = DateTime.now,
  });

  final IpInfoFetch _fetch;
  final Duration maxAge;
  final int capacity;
  final DateTime Function() now;

  final _cache = <String, ({IpDetails details, DateTime at})>{};
  final _pending = <String, Future<IpDetails?>>{};

  IpDetails? cached(String ip) {
    final entry = _cache[ip];
    if (entry == null) return null;
    if (now().difference(entry.at) < maxAge) return entry.details;
    _cache.remove(ip);
    return null;
  }

  /// Null when no source answered or [ip] is not a public address.
  Future<IpDetails?> lookup(String ip) {
    if (!isPublicIp(ip)) return Future.value();
    if (cached(ip) case final details?) return Future.value(details);
    return _pending[ip] ??= _ask(ip).whenComplete(() {
      _pending.remove(ip);
    });
  }

  Future<IpDetails?> _ask(String ip) async {
    for (final source in ipInfoDetailSources) {
      try {
        final json = jsonDecode(await _fetch(source.uriOf(ip)));
        final details = json is Map ? source.parse(json) : null;
        if (details == null || details.isEmpty) continue;
        if (_cache.length >= capacity) _cache.remove(_cache.keys.first);
        _cache[ip] = (details: details, at: now());
        return details;
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}

Future<String> fetchIpInfo(Dio dio, Uri uri) async {
  final cancelToken = CancelToken();
  final response = await dio
      .getUri<String>(
        uri,
        cancelToken: cancelToken,
        options: Options(responseType: ResponseType.plain),
      )
      .timeout(
        const Duration(seconds: 6),
        onTimeout: () {
          cancelToken.cancel();
          throw TimeoutException('ip info lookup');
        },
      );
  return response.data ?? '';
}
