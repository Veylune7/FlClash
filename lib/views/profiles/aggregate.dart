import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/extend/landings.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AggregateProfileView extends ConsumerStatefulWidget {
  final int? profileId;

  const AggregateProfileView({super.key, this.profileId});

  @override
  ConsumerState<AggregateProfileView> createState() =>
      _AggregateProfileViewState();
}

class _AggregateProfileViewState extends ConsumerState<AggregateProfileView> {
  late final TextEditingController _nameController;
  final _sources = <AggregateSource>[];
  List<AggregateInvalidSource> _invalidSources = const [];
  List<String> _migrationInlineNodes = const [];
  AggregateMergeReport? _lastReport;
  int? _scriptId;
  bool _enablePrefix = true;
  bool _excludeAdNodes = false;
  bool _saving = false;
  bool _syncing = false;
  String? _error;

  bool get _isEditing => widget.profileId != null;
  bool get _busy => _saving || _syncing;

  @override
  void initState() {
    super.initState();
    final profileId = widget.profileId;
    if (profileId == null) {
      _nameController = TextEditingController(
        text: currentAppLocalizations.kirz_aggregateDefaultName,
      );
      return;
    }
    final profile = ref.read(profilesProvider).getProfile(profileId);
    final spec = ref.read(aggregateProfilesProvider)[profileId];
    _nameController = TextEditingController(text: profile?.realLabel ?? '');
    _scriptId = profile?.scriptId;
    if (spec != null) {
      _enablePrefix = spec.enablePrefix;
      _excludeAdNodes = spec.excludeAdNodes;
      _sources.addAll(spec.sources);
      _invalidSources = spec.invalidSources;
      _migrationInlineNodes = spec.migrationInlineNodes;
      _lastReport = spec.lastReport;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Set<String> _takenTags({int? excludeIndex}) => {
    for (var i = 0; i < _sources.length; i++)
      if (i != excludeIndex) _sources[i].tag,
  };

  void _addSource(Profile profile) {
    if (_sources.any((s) => s.profileId == profile.id)) return;
    final tag = defaultAggregateTag(
      _sources.length,
      existingTags: _takenTags(),
    );
    setState(() {
      _sources.add(AggregateSource(profileId: profile.id, tag: tag));
      _error = null;
    });
  }

  void _removeSource(int profileId) {
    setState(() {
      _sources.removeWhere((s) => s.profileId == profileId);
      _error = null;
    });
  }

  void _updateTag(int profileId, String tag) {
    final index = _sources.indexWhere((s) => s.profileId == profileId);
    if (index == -1) return;
    setState(() {
      _sources[index] = _sources[index].copyWith(tag: tag);
      _error = null;
    });
  }

  void _moveSource(int index, int delta) {
    final next = index + delta;
    if (next < 0 || next >= _sources.length) return;
    setState(() {
      final item = _sources.removeAt(index);
      _sources.insert(next, item);
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(aggregateProfilesProvider.notifier)
          .saveAggregate(
            editingProfileId: widget.profileId,
            label: _nameController.text,
            sources: List<AggregateSource>.of(_sources),
            enablePrefix: _enablePrefix,
            excludeAdNodes: _excludeAdNodes,
            scriptId: _scriptId,
          );
      if (!mounted) return;
      if (!result.succeeded) {
        setState(() {
          _error = result.error;
          if (result.outcome != null) {
            _lastReport = result.outcome!.report;
          }
        });
        return;
      }
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _syncAndRebuild() async {
    final profileId = widget.profileId;
    if (profileId == null || _busy) return;
    setState(() {
      _syncing = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(aggregateProfilesProvider.notifier)
          .syncSourcesAndRebuild(profileId);
      if (!mounted) return;
      setState(() {
        if (result.outcome != null) {
          _lastReport = result.outcome!.report;
        }
        _error = result.error;
      });
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _dismissMigrationInline() async {
    final profileId = widget.profileId;
    if (profileId == null) return;
    await ref
        .read(aggregateProfilesProvider.notifier)
        .clearMigrationInlineNodes(profileId);
    if (mounted) setState(() => _migrationInlineNodes = const []);
  }

  void _openLandings() {
    final profileId = widget.profileId;
    if (profileId == null) return;
    unawaited(BaseNavigator.push(context, LandingsView(profileId)));
  }

  List<Profile> _candidates(
    List<Profile> allProfiles,
    Map<int, AggregateProfileSpec> specs,
  ) => [
    for (final profile in allProfiles)
      if (profile.type != ProfileType.custom &&
          profile.id != widget.profileId &&
          !specs.containsKey(profile.id))
        profile,
  ];

  Widget _buildBasicsSection(AppLocalizations l) {
    final scripts = ref.watch(scriptsProvider).value ?? const <Script>[];
    final labels = {for (final script in scripts) script.id: script.label};
    final selectedScript = labels.containsKey(_scriptId) ? _scriptId : null;
    return generateSection(
      items: [
        FormRow(
          title: l.name,
          trailing: FormRowTextField(
            controller: _nameController,
            hintText: l.required,
            textInputAction: TextInputAction.done,
            inputFormatters: TextInputLimits.limit(TextInputLimits.name),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
        ),
        ListItem<int?>.options(
          title: Text(l.extendScript),
          options: [null, ...labels.keys],
          sectionStarts: {...labels.keys.take(1)},
          value: selectedScript,
          textBuilder: (id) => labels[id] ?? l.none,
          enabled: !_busy,
          onChanged: (id) => setState(() => _scriptId = id),
        ),
      ],
    );
  }

  Widget _buildOptionsSection(AppLocalizations l) => generateSection(
    items: [
      SwitchFormRow(
        title: l.kirz_aggregateEnablePrefix,
        value: _enablePrefix,
        onChanged: _busy ? null : (v) => setState(() => _enablePrefix = v),
      ),
      SwitchFormRow(
        title: l.kirz_aggregateExcludeAdNodes,
        value: _excludeAdNodes,
        onChanged: _busy ? null : (v) => setState(() => _excludeAdNodes = v),
      ),
    ],
    footer:
        '${l.kirz_aggregateEnablePrefixDesc}\n'
        '${l.kirz_aggregateExcludeAdNodesDesc}\n'
        '${l.kirz_aggregateTagChangeHint}',
  );

  Widget _buildSelectedSection(
    AppLocalizations l,
    Map<int, Profile> profilesById,
  ) {
    if (_sources.isEmpty) {
      return generateSection(
        title: l.kirz_aggregateSelectedSources,
        items: [
          ListItem(
            title: Text(
              l.kirz_aggregateSourcesEmpty,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      );
    }
    return generateSection(
      title: l.kirz_aggregateSelectedSources,
      items: [
        for (var i = 0; i < _sources.length; i++)
          _SelectedSourceRow(
            key: ValueKey(_sources[i].profileId),
            source: _sources[i],
            profile: profilesById[_sources[i].profileId],
            tagIssue: validateAggregateTag(
              _sources[i].tag,
              existingTags: _takenTags(excludeIndex: i),
            ),
            canMoveUp: !_busy && i > 0,
            canMoveDown: !_busy && i < _sources.length - 1,
            enabled: !_busy,
            onTagChanged: (tag) => _updateTag(_sources[i].profileId, tag),
            onMoveUp: () => _moveSource(i, -1),
            onMoveDown: () => _moveSource(i, 1),
            onRemove: () => _removeSource(_sources[i].profileId),
          ),
      ],
    );
  }

  Widget _buildCandidatesSection(
    AppLocalizations l,
    List<Profile> candidates,
  ) {
    final selectedIds = {for (final s in _sources) s.profileId};
    return generateSection(
      title: l.kirz_aggregateAvailableSources,
      items: candidates.isEmpty
          ? [
              ListItem(
                title: Text(
                  l.kirz_aggregateNoAvailableSources,
                  style: AppTextStyle.subheadline
                      .of(context)
                      .copyWith(color: context.colorScheme.onSurfaceVariant),
                ),
              ),
            ]
          : [
              for (final profile in candidates)
                DecorationListItem(
                  key: ValueKey('candidate_${profile.id}'),
                  isSelected: selectedIds.contains(profile.id),
                  title: Text(profile.realLabel),
                  subtitle: Text(
                    profile.type == ProfileType.url ? l.remote : l.local,
                  ),
                  trailing: SelectionCheck(
                    visible: selectedIds.contains(profile.id),
                  ),
                  onPressed: _busy
                      ? null
                      : () => selectedIds.contains(profile.id)
                            ? _removeSource(profile.id)
                            : _addSource(profile),
                ),
            ],
    );
  }

  Widget _buildNotices(BuildContext context, AppLocalizations l) {
    final colorScheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_invalidSources.isNotEmpty)
          NoticeBanner(
            glyph: AppGlyphs.warning,
            message:
                '${l.kirz_aggregateInvalidSourcesTitle}\n'
                '${l.kirz_aggregateInvalidSourcesDesc(_invalidSources.map((s) => s.displayName).join(', '))}',
            color: colorScheme.errorContainer,
            foregroundColor: colorScheme.onErrorContainer,
          ),
        if (_migrationInlineNodes.isNotEmpty) ...[
          NoticeBanner(
            glyph: AppGlyphs.info,
            message:
                '${l.kirz_aggregateInlineMigrationTitle}\n'
                '${l.kirz_aggregateInlineMigrationDesc(_migrationInlineNodes.join(', '))}',
            color: colorScheme.secondaryContainer,
            foregroundColor: colorScheme.onSecondaryContainer,
          ),
          generateSection(
            items: [
              if (_isEditing)
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.link),
                  title: Text(l.kirz_aggregateOpenLandings),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward),
                  onTap: _openLandings,
                ),
              ListItem(
                title: Text(l.kirz_aggregateDismissNotice),
                onTap: _dismissMigrationInline,
              ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final allProfiles = ref.watch(profilesProvider);
    final specs = ref.watch(aggregateProfilesProvider);
    final byId = {for (final p in allProfiles) p.id: p};
    final candidates = _candidates(allProfiles, specs);
    final report = _lastReport;
    final title = _isEditing
        ? l.kirz_aggregateEditTitle
        : l.kirz_aggregateNewTitle;
    return PopGuard(
      onPop: _saving ? (_) => false : null,
      child: Scaffold(
        title: title,
        iconActions: [
          if (_isEditing)
            IconButtonData(
              glyph: AppGlyphs.sync,
              tooltip: l.kirz_aggregateSyncAndRebuild,
              isLoading: _syncing,
              onPressed: _busy ? null : _syncAndRebuild,
            ),
        ],
        confirmationAction: IconButtonData(
          glyph: AppGlyphs.check,
          tooltip: l.save,
          isLoading: _saving,
          onPressed: _busy ? null : _save,
        ),
        body: SectionsView(
          banner: ErrorBanner(message: _error),
          children: [
            if (_invalidSources.isNotEmpty || _migrationInlineNodes.isNotEmpty)
              _buildNotices(context, l),
            _buildBasicsSection(l),
            _buildOptionsSection(l),
            _buildSelectedSection(l, byId),
            _buildCandidatesSection(l, candidates),
            if (_isEditing)
              generateSection(
                items: [
                  ListItem(
                    leading: _syncing
                        ? const ActivityIndicator(size: 20)
                        : const GlyphIcon(AppGlyphs.sync),
                    title: Text(l.kirz_aggregateSyncAndRebuild),
                    onTap: _busy ? null : _syncAndRebuild,
                  ),
                ],
              ),
            if (report != null)
              _AggregateReportSection(
                report: report,
                showFilteredRow: _excludeAdNodes,
              ),
          ],
        ),
      ),
    );
  }
}

class _SelectedSourceRow extends StatefulWidget {
  const _SelectedSourceRow({
    super.key,
    required this.source,
    required this.profile,
    required this.tagIssue,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.enabled,
    required this.onTagChanged,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
  });

  final AggregateSource source;
  final Profile? profile;
  final AggregateTagIssue? tagIssue;
  final bool canMoveUp;
  final bool canMoveDown;
  final bool enabled;
  final ValueChanged<String> onTagChanged;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onRemove;

  @override
  State<_SelectedSourceRow> createState() => _SelectedSourceRowState();
}

class _SelectedSourceRowState extends State<_SelectedSourceRow> {
  late final TextEditingController _tagController;

  @override
  void initState() {
    super.initState();
    _tagController = TextEditingController(text: widget.source.tag);
  }

  @override
  void didUpdateWidget(covariant _SelectedSourceRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source.tag != _tagController.text) {
      _tagController.value = TextEditingValue(
        text: widget.source.tag,
        selection: TextSelection.collapsed(offset: widget.source.tag.length),
      );
    }
  }

  @override
  void dispose() {
    _tagController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final title = widget.profile?.realLabel ?? '${widget.source.profileId}';
    final issue = widget.tagIssue;
    final issueText = issue == null ? null : formatAggregateTagIssue(issue, l);
    final subtitleItems = <Widget>[
      if (widget.profile == null)
        Text(
          l.kirz_aggregateSourceMissing,
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.error),
        ),
      if (issueText != null)
        Text(
          issueText,
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.error),
        ),
    ];
    return DecorationListItem(
      invalid: issue != null || widget.profile == null,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitleItems.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: subtitleItems,
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 72,
            child: IgnorePointer(
              ignoring: !widget.enabled,
              child: FormRowTextField(
                controller: _tagController,
                hintText: l.kirz_aggregateTagHint,
                autocorrect: false,
                textInputAction: TextInputAction.done,
                onChanged: widget.onTagChanged,
              ),
            ),
          ),
          MinIconButtonTheme(
            child: IconButton(
              tooltip: l.kirz_aggregateMoveUp,
              icon: const GlyphIcon(AppGlyphs.arrowUp),
              onPressed: widget.canMoveUp ? widget.onMoveUp : null,
            ),
          ),
          MinIconButtonTheme(
            child: IconButton(
              tooltip: l.kirz_aggregateMoveDown,
              icon: const GlyphIcon(AppGlyphs.arrowDown),
              onPressed: widget.canMoveDown ? widget.onMoveDown : null,
            ),
          ),
          MinIconButtonTheme(
            child: IconButton(
              tooltip: l.kirz_aggregateRemoveSource,
              icon: GlyphIcon(AppGlyphs.delete, color: colorScheme.error),
              onPressed: widget.enabled ? widget.onRemove : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _AggregateReportSection extends StatelessWidget {
  const _AggregateReportSection({
    required this.report,
    required this.showFilteredRow,
  });

  final AggregateMergeReport report;
  final bool showFilteredRow;

  Widget _countRow(
    BuildContext context,
    String label,
    String value, {
    bool warn = false,
  }) {
    final color = warn ? context.colorScheme.error : null;
    return ListItem(
      title: Text(label, style: color == null ? null : TextStyle(color: color)),
      trailing: Text(
        value,
        style: color == null
            ? context.listValueStyle
            : context.listValueStyle.copyWith(color: color),
      ),
    );
  }

  Widget _detailRow(
    BuildContext context,
    String label,
    String detail, {
    String? count,
    bool warn = false,
  }) {
    final color = warn ? context.colorScheme.error : null;
    return ListItem(
      title: Text(label, style: color == null ? null : TextStyle(color: color)),
      subtitle: Text(
        detail,
        style: AppTextStyle.footnote
            .of(context)
            .copyWith(color: color ?? context.colorScheme.onSurfaceVariant),
      ),
      trailing: count == null
          ? null
          : Text(
              count,
              style: color == null
                  ? context.listValueStyle
                  : context.listValueStyle.copyWith(color: color),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final items = <Widget>[
      _countRow(context, l.kirz_aggregateReportTotal, '${report.totalProxies}'),
      if (showFilteredRow || report.filteredAdCount > 0)
        _countRow(
          context,
          l.kirz_aggregateReportFilteredAds,
          '${report.filteredAdCount}',
        ),
      if (report.remappedDialerCount > 0)
        _countRow(
          context,
          l.kirz_aggregateReportRemappedDialers,
          '${report.remappedDialerCount}',
        ),
      if (report.droppedDialerCount > 0 || report.brokenChainNodes.isNotEmpty)
        _detailRow(
          context,
          l.kirz_aggregateReportBrokenChains,
          report.brokenChainNodes.join(', '),
          count: '${report.droppedDialerCount}',
          warn: true,
        ),
      if (report.skippedProxyProviders > 0)
        _countRow(
          context,
          l.kirz_aggregateReportSkippedProviders,
          '${report.skippedProxyProviders}',
          warn: true,
        ),
      if (report.retainedDnsPolicySources.isNotEmpty)
        _detailRow(
          context,
          l.kirz_aggregateReportPrivateDnsRetained,
          report.retainedDnsPolicySources.join(', '),
        ),
      if (report.dnsPolicyConflictSources.isNotEmpty)
        _detailRow(
          context,
          l.kirz_aggregateReportPrivateDnsConflict,
          report.dnsPolicyConflictSources.join('; '),
          warn: true,
        ),
      if (report.privateDnsSources.isNotEmpty)
        _detailRow(
          context,
          l.kirz_aggregateReportPrivateDns,
          report.privateDnsSources.join(', '),
          warn: true,
        ),
      if (report.hostsSources.isNotEmpty)
        _detailRow(
          context,
          l.kirz_aggregateReportHosts,
          report.hostsSources.join(', '),
          warn: true,
        ),
      if (report.failedSources.isNotEmpty)
        _detailRow(
          context,
          l.kirz_aggregateReportFailedSources,
          report.failedSources.join('; '),
          warn: true,
        ),
      if (report.missingSources.isNotEmpty)
        _detailRow(
          context,
          l.kirz_aggregateReportMissingSources,
          report.missingSources.join(', '),
          warn: true,
        ),
      if (report.lastError.isNotEmpty)
        _detailRow(
          context,
          l.kirz_aggregateReportLastError,
          sanitizeAggregateLogError(report.lastError),
          warn: true,
        ),
    ];
    return generateSection(title: l.kirz_aggregateReportTitle, items: items);
  }
}
