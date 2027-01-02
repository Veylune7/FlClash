import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

enum IpCategory { public, tun, local }

class IpDetails {
  final String? countryCode;
  final String? region;
  final String? province;
  final String? city;
  final String? asn;
  final String? isp;
  final String? org;

  const IpDetails({
    this.countryCode,
    this.region,
    this.province,
    this.city,
    this.asn,
    this.isp,
    this.org,
  });

  factory IpDetails.known(List<String> geoIp, String asn) {
    final match = _knownAsn.firstMatch(asn.trim());
    final codes = [for (final code in geoIp) ?_text(code)?.toUpperCase()];
    final singleCode = codes.length == 1 ? _countryCode(codes.single) : null;
    return IpDetails(
      countryCode: singleCode,
      region: codes.isEmpty ? null : codes.join(' '),
      asn: match == null ? _text(asn) : _asn(match.group(1)),
      isp: match == null ? null : _text(match.group(2)),
    );
  }

  IpDetails orElse(IpDetails other) => IpDetails(
    countryCode: countryCode ?? other.countryCode,
    region: region ?? other.region,
    province: province ?? other.province,
    city: city ?? other.city,
    asn: asn ?? other.asn,
    isp: isp ?? other.isp,
    org: org ?? other.org,
  );

  String? get locationLabel {
    final p = province;
    final c = city;
    if (p == null) return c;
    if (c == null || c.toLowerCase() == p.toLowerCase()) return p;
    return '$p · $c';
  }

  bool get isEmpty =>
      countryCode == null &&
      region == null &&
      province == null &&
      city == null &&
      asn == null &&
      isp == null &&
      org == null;
}

final _knownAsn = RegExp(r'^(?:AS)?(\d+)\s*(.*)$', caseSensitive: false);
final _asnNumber = RegExp(r'^(?:AS)?(\d+)', caseSensitive: false);
final _alpha2 = RegExp(r'^[A-Z]{2}$');
final _ipv4 = RegExp(r'^(0|[1-9]\d{0,2})(\.(0|[1-9]\d{0,2})){3}$');
final _ipv6 = RegExp(r'^[0-9A-Fa-f:.]+$');

InternetAddress? _parseStrictIp(String ip) {
  if (ip.isEmpty || ip.contains('%')) return null;
  final hasColon = ip.contains(':');
  final shaped = hasColon ? _ipv6.hasMatch(ip) : _ipv4.hasMatch(ip);
  if (!shaped) return null;
  final parsed = InternetAddress.tryParse(ip);
  if (parsed == null) return null;
  final expectedType = hasColon
      ? InternetAddressType.IPv6
      : InternetAddressType.IPv4;
  return parsed.type == expectedType ? parsed : null;
}

String? ipOfEndpoint(String endpoint) {
  if (_parseStrictIp(endpoint) != null) return endpoint;
  final cut = endpoint.lastIndexOf(':');
  if (cut < 0) return null;
  var host = endpoint.substring(0, cut);
  final bracketed = host.startsWith('[') && host.endsWith(']');
  if (bracketed) {
    host = host.substring(1, host.length - 1);
  } else if (host.contains(':')) {
    return null;
  }
  return _parseStrictIp(host) == null ? null : host;
}

bool _isMappedV4(List<int> b) =>
    b.length == 16 &&
    b.take(10).every((octet) => octet == 0) &&
    b[10] == 255 &&
    b[11] == 255;

bool _isTunV4(List<int> b) =>
    (b[0] == 198 && (b[1] == 18 || b[1] == 19)) ||
    (b[0] == 198 && b[1] == 51 && b[2] == 100);

bool _isTunBytes(List<int> b) {
  if (b.length == 4) return _isTunV4(b);
  if (_isMappedV4(b)) return _isTunV4(b.sublist(12));
  return b[0] == 0xfd &&
      b[1] == 0xfe &&
      b[2] == 0xdc &&
      b[3] == 0xba &&
      b[4] == 0x98 &&
      b[5] == 0x76;
}

bool _isPublicV4(List<int> b) {
  final (x, y, z) = (b[0], b[1], b[2]);
  return !(x == 0 ||
      x == 10 ||
      x == 127 ||
      x >= 224 ||
      (x == 100 && y >= 64 && y < 128) ||
      (x == 169 && y == 254) ||
      (x == 172 && y >= 16 && y < 32) ||
      (x == 192 && y == 0 && (z == 0 || z == 2)) ||
      (x == 192 && y == 88 && z == 99) ||
      (x == 192 && y == 168) ||
      (x == 198 && (y == 18 || y == 19)) ||
      (x == 198 && y == 51 && z == 100) ||
      (x == 203 && y == 0 && z == 113));
}

bool _isPublicV6(List<int> b) {
  if (_isMappedV4(b)) return _isPublicV4(b.sublist(12));
  if (b[0] & 0xE0 != 0x20) return false;
  if (b[0] == 0x20 && b[1] == 0x02) return false;
  if (b[0] == 0x20 && b[1] == 0x01) {
    if (b[2] == 0x0d && b[3] == 0xb8) return false;
    if (b[2] == 0x00 && b[3] == 0x00) return false;
    if (b[2] == 0x00 && b[3] == 0x02 && b[4] == 0x00 && b[5] == 0x00) {
      return false;
    }
    if (b[2] == 0x00 && (b[3] & 0xF0 == 0x10 || b[3] & 0xF0 == 0x20)) {
      return false;
    }
  }
  if (b[0] == 0x3f && b[1] == 0xff && b[2] & 0xF0 == 0x00) return false;
  return true;
}

IpCategory? classifyIp(String ip) {
  final bytes = _parseStrictIp(ip)?.rawAddress;
  if (bytes == null) return null;
  if (_isTunBytes(bytes)) return IpCategory.tun;
  final isPublic = bytes.length == 4 ? _isPublicV4(bytes) : _isPublicV6(bytes);
  return isPublic ? IpCategory.public : IpCategory.local;
}

bool isPublicIp(String ip) => classifyIp(ip) == IpCategory.public;

String? _text(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

String? _countryCode(Object? value) {
  final code = _text(value)?.toUpperCase();
  return code != null && _alpha2.hasMatch(code) ? code : null;
}

String? _asn(Object? value) {
  final digits = switch (value) {
    final int number => '$number',
    final String text => _asnNumber.firstMatch(text.trim())?.group(1),
    _ => null,
  };
  return digits == null || digits == '0' ? null : 'AS$digits';
}

String? _orgNameWithoutAsn(String? value) {
  if (value == null) return null;
  final match = _knownAsn.firstMatch(value);
  return match == null ? value : _text(match.group(2)) ?? value;
}

String? _region(Object? name, String? code) {
  final country = _text(name);
  if (country == null || code == null) return country ?? code;
  return '$country ($code)';
}

Map<Object?, Object?> _object(Object? value) => value is Map ? value : const {};

IpDetails? _fromIpQuery(Map<Object?, Object?> json) {
  final location = _object(json['location']);
  final isp = _object(json['isp']);
  final code = _countryCode(location['country_code']);
  final org = _text(isp['org']);
  return IpDetails(
    countryCode: code,
    region: _region(location['country'], code),
    province: _text(location['state']),
    city: _text(location['city']),
    asn: _asn(isp['asn']),
    isp: _text(isp['isp']) ?? org,
    org: org,
  );
}

IpDetails? _fromIpWhoIs(Map<Object?, Object?> json) {
  if (json['success'] != true) return null;
  final connection = _object(json['connection']);
  final code = _countryCode(json['country_code']);
  final org = _text(connection['org']);
  return IpDetails(
    countryCode: code,
    region: _region(json['country'], code),
    province: _text(json['region']),
    city: _text(json['city']),
    asn: _asn(connection['asn']),
    isp: _text(connection['isp']) ?? org,
    org: org,
  );
}

IpDetails? _fromGeoJs(Map<Object?, Object?> json) {
  final code = _countryCode(json['country_code']);
  final orgName = _text(json['organization_name']);
  final rawOrg = _text(json['organization']);
  return IpDetails(
    countryCode: code,
    region: _region(json['country'], code),
    province: _text(json['region']),
    city: _text(json['city']),
    asn: _asn(json['asn']) ?? _asn(rawOrg),
    isp: orgName ?? _orgNameWithoutAsn(rawOrg),
    org: orgName,
  );
}

const _ipInfoTimeout = Duration(seconds: 6);
const _ipInfoMaxBytes = 64 * 1024;
const _allowedIpInfoHosts = {'api.ipquery.io', 'ipwho.is', 'get.geojs.io'};

final class IpInfoCancelledException implements Exception {
  const IpInfoCancelledException();
}

class IpInfoCancelToken {
  var _cancelled = false;
  final _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final listeners = [..._listeners];
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}

typedef IpInfoHttpClientFactory = HttpClient Function();

typedef IpInfoFetch =
    Future<String> Function(Uri uri, {IpInfoCancelToken? cancelToken});

class IpInfoSource {
  final Uri Function(String ip) uriOf;
  final IpDetails? Function(Map<Object?, Object?> json) parse;

  const IpInfoSource(this.uriOf, this.parse);
}

final ipInfoDetailSources = [
  IpInfoSource(
    (ip) => Uri.https('api.ipquery.io', '/$ip', const {'format': 'json'}),
    _fromIpQuery,
  ),
  IpInfoSource((ip) => Uri.https('ipwho.is', '/$ip'), _fromIpWhoIs),
  IpInfoSource(
    (ip) => Uri.https('get.geojs.io', '/v1/ip/geo/$ip.json'),
    _fromGeoJs,
  ),
];

class IpInfoLookup {
  IpInfoLookup(
    this._fetch, {
    this.maxAge = const Duration(hours: 1),
    this.capacity = 256,
    this.now = DateTime.now,
  });

  factory IpInfoLookup.withHttpClient(
    IpInfoHttpClientFactory clientFactory, {
    Duration maxAge = const Duration(hours: 1),
    int capacity = 256,
    DateTime Function() now = DateTime.now,
    Duration timeout = _ipInfoTimeout,
  }) => IpInfoLookup(
    (uri, {cancelToken}) => fetchIpInfo(
      uri,
      clientFactory: clientFactory,
      cancelToken: cancelToken,
      timeout: timeout,
    ),
    maxAge: maxAge,
    capacity: capacity,
    now: now,
  );

  final IpInfoFetch _fetch;
  final Duration maxAge;
  final int capacity;
  final DateTime Function() now;

  final _cache = <String, ({IpDetails details, DateTime at})>{};
  final _pending = <String, Future<IpDetails?>>{};

  IpDetails? cached(String ip) {
    final key = _parseStrictIp(ip)?.address ?? ip;
    final entry = _cache[key];
    if (entry == null) return null;
    if (now().difference(entry.at) < maxAge) return entry.details;
    _cache.remove(key);
    return null;
  }

  Future<IpDetails?> lookup(String ip, {IpInfoCancelToken? cancelToken}) {
    final parsed = _parseStrictIp(ip);
    if (parsed == null || !isPublicIp(ip)) return Future.value();
    final target = parsed.address;
    if (cached(target) case final details?) return Future.value(details);
    if (cancelToken != null) {
      return _ask(target, cancelToken: cancelToken);
    }
    return _pending[target] ??= _ask(target).whenComplete(() {
      _pending.remove(target);
    });
  }

  Future<IpDetails?> _ask(String ip, {IpInfoCancelToken? cancelToken}) async {
    for (final source in ipInfoDetailSources) {
      if (cancelToken?.isCancelled ?? false) return null;
      try {
        final body = await _fetch(source.uriOf(ip), cancelToken: cancelToken);
        if (cancelToken?.isCancelled ?? false) return null;
        final json = jsonDecode(body);
        final details = json is Map ? source.parse(json) : null;
        if (details == null || details.isEmpty) continue;
        if (_cache.length >= capacity) _cache.remove(_cache.keys.first);
        _cache[ip] = (details: details, at: now());
        return details;
      } on IpInfoCancelledException {
        return null;
      } catch (_) {
        if (cancelToken?.isCancelled ?? false) return null;
        continue;
      }
    }
    return null;
  }
}

Future<String> fetchIpInfo(
  Uri uri, {
  IpInfoHttpClientFactory clientFactory = HttpClient.new,
  IpInfoCancelToken? cancelToken,
  Duration timeout = _ipInfoTimeout,
}) async {
  if (uri.scheme != 'https' || !_allowedIpInfoHosts.contains(uri.host)) {
    throw ArgumentError.value(uri, 'uri', 'Disallowed IP lookup endpoint');
  }
  if (cancelToken?.isCancelled ?? false) {
    throw const IpInfoCancelledException();
  }
  final client = clientFactory()..connectionTimeout = timeout;
  var timedOut = false;
  void abort() => client.close(force: true);
  cancelToken?.onCancel(abort);
  final timer = Timer(timeout, () {
    timedOut = true;
    abort();
  });
  try {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close();
    if (cancelToken?.isCancelled ?? false) {
      throw const IpInfoCancelledException();
    }
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (cancelToken?.isCancelled ?? false) {
        throw const IpInfoCancelledException();
      }
      if (bytes.length + chunk.length > _ipInfoMaxBytes) {
        throw const FormatException('IP info response too large');
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  } catch (_) {
    if (cancelToken?.isCancelled ?? false) {
      throw const IpInfoCancelledException();
    }
    if (timedOut) {
      throw TimeoutException('ip info lookup', timeout);
    }
    rethrow;
  } finally {
    timer.cancel();
    cancelToken?.removeListener(abort);
    client.close(force: true);
  }
}
