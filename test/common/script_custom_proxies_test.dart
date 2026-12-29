import 'package:fl_clash/common/script_custom_proxies.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('findCustomProxyConfigsBlock', () {
    test('extracts a top-level const array declaration', () {
      const source = '''
// header
const customProxyConfigs = [
  {
    name: 'JP-Landing',
    type: 'vless',
    'dialer-proxy': 'Front',
  },
];

function main(config) {
  return config;
}
''';
      final block = findCustomProxyConfigsBlock(source);
      expect(block, isNotNull);
      expect(block!.kind, CustomProxyConfigsKind.declaration);
      expect(block.isEmptyLiteral, isFalse);
      expect(block.rawBlock, startsWith('const customProxyConfigs = ['));
      expect(block.rawBlock, endsWith('];'));
      expect(block.rawValue, contains("'dialer-proxy': 'Front'"));
    });

    test('ignores identifiers inside comments, strings and member access', () {
      const source = '''
// const customProxyConfigs = [{ name: 'ignored' }];
const note = "const customProxyConfigs = [{ name: 'string' }];";
const pattern = /['"]/g;
config.customProxyConfigs = [{ name: 'member' }];
let customProxyConfigs = [
  { name: "Real [1] {2}", note: `tpl \${1 + 2}` },
];
''';
      final block = findCustomProxyConfigsBlock(source);
      expect(block, isNotNull);
      expect(block!.rawValue, contains('Real [1] {2}'));
      expect(block.rawValue, isNot(contains('member')));
    });

    test('detects an empty literal with comments inside', () {
      const source = '''
const customProxyConfigs = [
  // paste custom proxies here
];
''';
      final block = findCustomProxyConfigsBlock(source);
      expect(block, isNotNull);
      expect(block!.isEmptyLiteral, isTrue);
    });

    test('extracts an object property literal', () {
      const source = '''
const options = {
  customProxyConfigs: [
    { name: 'HK-Exit', type: 'ss' },
  ],
};
''';
      final block = findCustomProxyConfigsBlock(source);
      expect(block, isNotNull);
      expect(block!.kind, CustomProxyConfigsKind.property);
      expect(block.isEmptyLiteral, isFalse);
      expect(block.rawValue, contains('HK-Exit'));
    });

    test('returns null on unbalanced brackets', () {
      const source = 'const customProxyConfigs = [ { name: "broken" ;';
      expect(findCustomProxyConfigsBlock(source), isNull);
    });
  });

  group('preserveCustomProxyConfigs', () {
    test('inserts local declaration before main when remote omits it', () {
      const local = '''
const customProxyConfigs = [
  { name: 'US-Landing', 'dialer-proxy': 'Relay' },
];

function main(config) {
  return config;
}
''';
      const remote = '''
// concordScript v2
function main(config) {
  config.version = 2;
  return config;
}
''';
      final result = preserveCustomProxyConfigs(local: local, remote: remote);
      expect(result.preserved, isTrue);
      expect(result.content, contains("name: 'US-Landing'"));
      expect(result.content, contains('config.version = 2;'));
      expect(
        result.content.indexOf('const customProxyConfigs'),
        lessThan(result.content.indexOf('function main')),
      );
    });

    test('replaces empty remote placeholder while keeping remote wrapper', () {
      const local = '''
const customProxyConfigs = [
  { name: 'SG-Landing', 'dialer-proxy': 'Entry' },
];
''';
      const remote = '''
const options = {
  customProxyConfigs: [],
  enable: true,
};
''';
      final result = preserveCustomProxyConfigs(local: local, remote: remote);
      expect(result.preserved, isTrue);
      expect(result.content, contains('const options = {'));
      expect(result.content, contains("name: 'SG-Landing'"));
      expect(result.content, contains('enable: true,'));
    });

    test('keeps remote content when remote already has non-empty configs', () {
      const local = "const customProxyConfigs = [{ name: 'Local' }];";
      const remote = "const customProxyConfigs = [{ name: 'Remote' }];";
      final result = preserveCustomProxyConfigs(local: local, remote: remote);
      expect(result.preserved, isFalse);
      expect(result.content, remote);
    });

    test('keeps remote content when local has no customProxyConfigs', () {
      const local = 'function main(config) { return config; }';
      const remote = 'function main(config) { return { ...config, v: 2 }; }';
      final result = preserveCustomProxyConfigs(local: local, remote: remote);
      expect(result.preserved, isFalse);
      expect(result.content, remote);
    });

    test('promotes local property literal when remote has no block', () {
      const local = '''
const opts = {
  customProxyConfigs: [{ name: 'TW-Landing' }],
};
''';
      const remote = 'const main = (config) => config;\n';
      final result = preserveCustomProxyConfigs(local: local, remote: remote);
      expect(result.preserved, isTrue);
      expect(
        result.content,
        contains("const customProxyConfigs = [{ name: 'TW-Landing' }];"),
      );
      expect(result.content, contains('const main = (config) => config;'));
    });
  });
}
