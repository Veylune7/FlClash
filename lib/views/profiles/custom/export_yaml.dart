import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/custom_profile_export.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> exportCustomProfileYaml(
  BuildContext context,
  WidgetRef ref,
  Profile profile,
) async {
  final appLocalizations = context.appLocalizations;
  final saved = await globalState.safeRun<bool>(() async {
    final (appProxies, proxyDialers, proxyGroups, rules, allRuleProviders) =
        await (
          ref.read(customProxiesProvider.future),
          ref.read(proxyDialersProvider(profile.id).future),
          ref.read(proxyGroupsProvider(profile.id).future),
          ref.read(profileRulesProvider(profile.id).future),
          ref.read(clashProvidersProvider.future),
        ).wait;
    final latestProfile =
        ref.read(profileProvider(profile.id)) ?? profile;
    final allProfiles = ref.read(profilesProvider);
    final doc = buildCustomProfileExportDocument(
      profile: latestProfile,
      appProxies: appProxies,
      proxyDialers: proxyDialers,
      proxyGroups: proxyGroups,
      rules: rules,
      allProfiles: allProfiles,
      allRuleProviders: allRuleProviders,
    );
    final yamlText = await encodeYamlTask(doc);
    final uri = await picker.saveFile(
      latestProfile.exportFileName,
      Uint8List.fromList(utf8.encode(yamlText)),
    );
    return uri != null;
  }, title: appLocalizations.exportFile);
  if (saved == true && context.mounted) {
    dialogs.showBanner(
      appLocalizations.exportSuccess,
      level: BannerLevel.success,
    );
  }
}
