import 'package:flutter/material.dart';

import '../../domain/models.dart';
import '../../ui/controls.dart';
import '../../ui/orbit_icons.dart';
import '../../ui/panels.dart';

String _size(int? bytes) {
  if (bytes == null) return '—';
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
  var n = bytes.toDouble();
  var i = 0;
  while (n >= 1024 && i < units.length - 1) {
    n /= 1024;
    i++;
  }
  var digits = n.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  if (digits == '1024' && i < units.length - 1) {
    digits = '1';
    i++;
  }
  return '$digits\u00a0${units[i]}';
}

String _activity(BuildContext context, int? stamp) {
  if (stamp == null || stamp == 0) return 'No Activity';
  final date = DateTime.fromMicrosecondsSinceEpoch(stamp), now = DateTime.now();
  final local = MaterialLocalizations.of(context);
  if (dateKey(now) == dateKey(date)) {
    if (now.difference(date).inMinutes < 1) return 'Just Now';
    return local.formatTimeOfDay(TimeOfDay.fromDateTime(date));
  }
  if (dateKey(DateTime(now.year, now.month, now.day - 1)) == dateKey(date)) {
    return 'Yesterday';
  }
  return local.formatShortDate(date);
}

String databaseSummary(
  BuildContext context,
  Json item, {
  bool withSize = false,
}) {
  final count = item['tables'];
  return [
    if (item['issue'] != null)
      item['issue']
    else if (count != null)
      count == 0 ? 'No Tables' : amount(count, 'table'),
    if (withSize)
      item['storage'] == null ? 'Storage unavailable' : _size(item['storage']),
    _activity(context, item['recent']),
  ].join(' · ');
}

class DatabasePage extends StatefulWidget {
  const DatabasePage({
    super.key,
    required this.initial,
    this.recover,
    this.active,
    this.select,
    required this.fetch,
    required this.create,
    required this.manage,
  });
  final VoidCallback? recover;
  final String? active;
  final ValueChanged<String>? select;
  final List<Json> initial;
  final Future<List<Json>> Function() fetch;
  final Future<void> Function() create;
  final Future<void> Function(Json, BuildContext) manage;
  @override
  State<DatabasePage> createState() => _DatabasePageState();
}

class _DatabasePageState extends State<DatabasePage>
    with WidgetsBindingObserver {
  final search = TextEditingController();
  String query = '';
  late List<Json> items = widget.initial;
  String? issue;
  bool loading = false, working = false, pending = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<void> refresh() async {
    if (loading || working) {
      pending = true;
      return;
    }
    setState(() {
      loading = true;
      issue = null;
    });
    try {
      do {
        pending = false;
        final next = await widget.fetch();
        if (!mounted) return;
        if (!pending) items = next;
      } while (pending);
    } catch (e) {
      if (mounted) issue = '$e';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> change([Json? item, BuildContext? anchor]) async {
    if (working || loading) return;
    FocusScope.of(context).unfocus();
    setState(() => working = true);
    String? problem;
    try {
      if (item == null) {
        await widget.create();
      } else {
        await widget.manage(item, anchor!);
      }
    } catch (e) {
      problem = '$e';
    } finally {
      if (mounted) {
        working = false;
        await refresh();
        if (mounted && problem != null) setState(() => issue = problem);
      }
    }
  }

  Widget row(Json item) {
    final String name = item['name'];
    final int? bytes = item['storage'];
    final String size = bytes == null
        ? loading
              ? '…'
              : '—'
        : _size(bytes);
    final text = TextStyle(
      fontSize: 13,
      color: muted(context),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final title = Text(name, style: strong.copyWith(fontSize: 15));
    final details = Text(databaseSummary(context, item), style: text);
    final storage = Semantics(
      label: bytes == null
          ? loading
                ? 'Reading Storage'
                : 'Storage unavailable'
          : 'Storage $size',
      excludeSemantics: true,
      child: Text(
        size,
        textAlign: TextAlign.end,
        softWrap: false,
        style: text.copyWith(fontWeight: FontWeight.w600),
      ),
    );
    final selected = widget.select != null && widget.active == item['id'];
    final enabled =
        !loading &&
        !working &&
        item['archived'] == 0 &&
        item['issue'] == null &&
        widget.select != null;
    final content = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(11, 10, 4, 10),
      child: Row(
        children: [
          OrbitIcon(
            item['archived'] == 1 ? OrbitGlyph.archive : OrbitGlyph.database,
            color: muted(context),
            size: 20,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: LayoutBuilder(
              builder: (c, box) {
                final scaled = MediaQuery.textScalerOf(c).scale(13);
                if (box.maxWidth < scaled * 12) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      title,
                      details,
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FittedBox(fit: BoxFit.scaleDown, child: storage),
                      ),
                    ],
                  );
                }
                final reflow = box.maxWidth < scaled * 18;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              title,
                              if (!reflow) ...[
                                const SizedBox(height: 3),
                                details,
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(width: scaled * 5.7, child: storage),
                      ],
                    ),
                    if (reflow) ...[const SizedBox(height: 3), details],
                  ],
                );
              },
            ),
          ),
          Builder(
            builder: (anchor) => action(
              OrbitGlyph.more,
              'Manage $name',
              working || loading ? null : () => change(item, anchor),
              color: muted(context),
            ),
          ),
        ],
      ),
    );
    return Material(
      key: ValueKey(item['id']),
      color: selected
          ? linkColor(context).withValues(alpha: .09)
          : Colors.transparent,
      child: widget.select == null
          ? content
          : Semantics(
              selected: selected,
              child: OrbitInk(
                onTap: enabled ? () => widget.select!(item['id']) : null,
                child: content,
              ),
            ),
    );
  }

  Widget section(String title, List<Json> list) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 52, 7),
        child: DefaultTextStyle(
          style: TextStyle(
            fontSize: 13,
            color: muted(context),
            fontWeight: FontWeight.w500,
          ),
          child: Row(
            children: [
              Expanded(child: Semantics(header: true, child: Text(title))),
              const SizedBox(width: 6),
              const Flexible(
                fit: FlexFit.loose,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text('Storage', textAlign: TextAlign.end),
                ),
              ),
            ],
          ),
        ),
      ),
      OrbitPanel([for (final item in list) row(item)]),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final shown = items.where(
      (p) => p['name'].toString().toLowerCase().contains(query),
    );
    final recent = shown.where((p) => p['archived'] == 0).toList();
    final archived = shown.where((p) => p['archived'] == 1).toList();
    return PopScope(
      canPop: !working,
      child: PageFrame(
        'Databases',
        Builder(
          builder: (c) => ListView(
            padding:
                OrbitFrame.clearance(c) +
                const EdgeInsets.fromLTRB(16, 2, 16, 24),
            children: [
              SearchPill(
                'Search Databases',
                search,
                (s) => setState(() => query = s.trim().toLowerCase()),
              ),
              if (widget.recover != null)
                TextButton(
                  onPressed: working ? null : widget.recover,
                  child: const Text("Recover unavailable database copies"),
                ).responsive(),
              if (issue != null) ...[
                gap,
                Text(issue!),
                TextButton(
                  onPressed: refresh,
                  child: const Text('Try Again'),
                ).responsive(),
              ],
              if (items.isEmpty && issue == null) ...[
                const SizedBox(height: 42),
                const Center(child: OrbitMark()),
                gap,
                Text(
                  loading
                      ? 'Reading databases…'
                      : 'Use + to create your first database.',
                  textAlign: TextAlign.center,
                ),
              ] else if (shown.isEmpty && issue == null) ...[
                gap,
                const Text('No matching databases.'),
              ],
              if (recent.isNotEmpty) section('Recent', recent),
              if (archived.isNotEmpty) section('Archived', archived),
              if (archived.isNotEmpty && recent.isEmpty && query.isEmpty) ...[
                gap,
                Text(
                  'Use the menu beside a database to restore it.',
                  style: TextStyle(color: muted(context)),
                ),
              ],
            ],
          ),
        ),
        trailing: Semantics(
          label: 'Create Database',
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: sky,
              foregroundColor: ink,
              minimumSize: const Size(72, 48),
              padding: const EdgeInsets.symmetric(horizontal: 22),
              shape: const StadiumBorder(),
            ),
            onPressed: working || loading ? null : () => change(),
            child: const OrbitIcon(OrbitGlyph.plus, size: 22, color: ink),
          ).responsive(),
        ),
      ),
    );
  }
}
