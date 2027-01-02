import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bulk resource update targets exclude scripts and local items', () {
    const remoteRule = ClashProvider(
      id: 1,
      label: 'Remote rule',
      url: 'https://example.com/rule.yaml',
      behavior: RuleProviderBehavior.domain,
    );
    const localRule = ClashProvider(id: 2, label: 'Local rule');
    final remoteModule = MitmModule(
      id: 3,
      name: 'Remote module',
      url: 'https://example.com/mod.sgmodule',
      lastUpdateTime: DateTime(2026),
    );
    final localModule = MitmModule(
      id: 4,
      name: 'Local module',
      lastUpdateTime: DateTime(2026),
    );
    final remoteIcons = IconSet(
      id: 5,
      name: 'Remote icons',
      url: 'https://example.com/icons.json',
      lastUpdateTime: DateTime(2026),
    );
    const localIcons = IconSet(id: 6, name: 'Local icons');

    final targets = buildResourceUpdateTargets(
      ruleSets: const [remoteRule, localRule],
      modules: [remoteModule, localModule],
      iconSets: [remoteIcons, localIcons],
    );

    expect(targets.where((item) => item.resource is ResourceScript), isEmpty);
    expect(
      [for (final item in targets) (item.key, item.label, item.resource)],
      [
        for (final geo in GeoResource.values)
          (geo.updatingKey, geo.name, ResourceGeo(id: geo.name)),
        (
          remoteRule.updatingKey,
          remoteRule.label,
          const ResourceRuleSet(id: 1),
        ),
        (
          remoteModule.updatingKey,
          remoteModule.name,
          const ResourceModule(id: 3),
        ),
        (
          remoteIcons.updatingKey,
          remoteIcons.name,
          const ResourceIconSet(id: 5),
        ),
      ],
    );
  });
}
