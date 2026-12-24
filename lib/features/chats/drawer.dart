import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../../domain/models.dart';
import '../../ui/action_surfaces.dart';
import '../../ui/controls.dart';
import '../../ui/orbit_controls.dart';
import '../../ui/orbit_icons.dart';
import '../../ui/panels.dart';
import 'drawer_tools.dart';

part 'chat_menu.dart';

class ChatDrawer extends StatefulWidget {
  const ChatDrawer({
    super.key,
    required this.current,
    this.resume,
    this.kept = const [],
    this.changes,
    required this.find,
    this.cancelSearch,
    required this.prepare,
    required this.onChat,
    required this.scope,
    required this.commit,
    required this.manage,
    required this.settings,
    this.toolsKey,
    required this.avatar,
    required this.name,
  });
  final ValueChanged<Json>? resume;
  final List<Json> kept;
  final Listenable? changes;
  final String current, name;
  final Widget avatar;
  final Future<bool> Function() prepare;
  final VoidCallback? cancelSearch;
  final Future<List<Json>> Function(String, int) find;
  final Future<Json> Function(String) scope;
  final Future<void> Function(Json, String?) commit;
  final ValueChanged<String> onChat;
  final VoidCallback manage, settings;
  final GlobalKey<OrbitDrawerToolsState>? toolsKey;
  @override
  State<ChatDrawer> createState() => _ChatDrawerState();
}

class _ChatDrawerState extends State<ChatDrawer> {
  final headerKey = GlobalKey();
  Future<bool>? ready;
  bool searching = false;
  final scroll = ScrollController(keepScrollOffset: false);
  final recent = <Json>[], matches = <Json>[];
  String term = '';
  String? problem;
  bool loading = false, more = false, recentMore = false;
  Timer? debounce;
  int ticket = 0;
  double prior = 0;
  List<Json> get rows => term.isEmpty ? recent : matches;

  @override
  void initState() {
    super.initState();
    widget.changes?.addListener(persisted);
    loading = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ticket == 0) read();
    });
  }

  Timer? refreshTimer;
  void persisted() {
    refreshTimer?.cancel();
    refreshTimer = Timer(const Duration(milliseconds: 200), () async {
      if (!mounted || editing || loading) return;
      final origin = ++ticket, query = term;
      try {
        final page = await widget.find(query, 0);
        if (!mounted || origin != ticket || query != term) return;
        setState(() {
          final ids = page.map((v) => v['id']).toSet();
          final tail = rows
              .skip(40)
              .where((v) => !ids.contains(v['id']))
              .toList();
          rows
            ..clear()
            ..addAll(page)
            ..addAll(tail);
          if (query.isNotEmpty) recent.clear();
          if (tail.isEmpty) more = page.length == 40;
        });
      } catch (e) {
        if (mounted && origin == ticket) setState(() => problem = '$e');
      }
    });
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    widget.changes?.removeListener(persisted);
    widget.cancelSearch?.call();
    ticket++;
    debounce?.cancel();

    scroll.dispose();
    super.dispose();
  }

  Future<void> read() async {
    final id = ++ticket, query = term;
    final list = rows;
    setState(() {
      loading = true;
      problem = null;
    });
    try {
      if (!await (ready ??= widget.prepare())) {
        ready = null;
        throw const Problem('Save your current draft to refresh chats.');
      }
      if (!mounted || id != ticket) return;
      final page = await widget.find(query, list.length);
      if (!mounted || id != ticket) return;
      setState(() {
        list.addAll(page);
        more = page.length == 40;
        if (query.isEmpty) recentMore = more;
      });
    } catch (e) {
      if (mounted && id == ticket) setState(() => problem = '$e');
    } finally {
      if (mounted && id == ticket) setState(() => loading = false);
    }
  }

  void search(String text) {
    final value = text.trim();
    if (value == term) return;
    widget.cancelSearch?.call();
    if (!searching && term.isEmpty && scroll.hasClients) prior = scroll.offset;
    ticket++;
    debounce?.cancel();
    setState(() {
      term = value;
      matches.clear();
      problem = null;
      more = value.isEmpty && recentMore;
      loading = value.isNotEmpty || recent.isEmpty;
    });
    final id = ticket;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && id == ticket && scroll.hasClients) {
        scroll.jumpTo(
          (value.isEmpty ? prior : 0.0).clamp(
            0.0,
            scroll.position.maxScrollExtent,
          ),
        );
      }
    });
    if (loading) {
      if (value.isEmpty) {
        read();
      } else {
        debounce = Timer(const Duration(milliseconds: 180), () {
          if (mounted && ticket == id) read();
        });
      }
    }
  }

  String group(Json c) {
    if (c['modified'] == 0) return 'Earlier';
    final now = DateTime.now(),
        date = DateTime.fromMicrosecondsSinceEpoch(c['modified']);
    final age = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
    if (age == 0) return 'Today';
    if (age == 1) return 'Yesterday';
    if (age > 1 && age < now.weekday) return 'Earlier This Week';
    return MaterialLocalizations.of(context).formatMonthYear(date);
  }

  bool editing = false;
  Future<void> edit(Json row, _Command command) async {
    if (editing) return;
    editing = true;
    final String id = row['id'];
    final active = widget.current == id;
    final original = widget.current;
    try {
      final scope = await widget.scope(id);
      if (!mounted ||
          original != widget.current ||
          ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final value = await showOrbitSheet<String>(
        context: context,
        guarded: true,
        builder: (_) => _ChatSheet(scope, command, widget.commit, widget.scope),
      );
      if (!mounted || value == null) return;
      ticket++;
      debounce?.cancel();
      setState(() {
        loading = false;
        problem = null;
        for (final list in [recent, matches]) {
          if (value.isEmpty) {
            list.removeWhere((e) => e['id'] == id);
          } else {
            for (final entry in list.where((e) => e['id'] == id)) {
              entry['title'] = value;
            }
          }
        }
      });
      if (value.isEmpty && active) {
        Scaffold.of(context).closeDrawer();
      } else if (term.isNotEmpty) {
        matches.clear();
        await read();
      } else if (recent.isEmpty && more) {
        await read();
      }
    } catch (e) {
      if (mounted) {
        await showOrbitSheet<void>(
          context: context,
          builder: (c) => OrbitSheetFrame(
            title: 'Chat Unavailable',
            body: Text(
              e is Problem ? e.message : 'Could not open this chat. Try again.',
            ),
            actions: [
              TextButton(
                onPressed: () => closeOrbitSheet(c),
                child: const Text('Close'),
              ).responsive(),
            ],
          ),
        );
      }
    } finally {
      editing = false;
    }
  }

  Widget thread(
    Json row,
    int index,
    List<Json> visible,
    Map<String, int> frequency,
    Map<String, int> sameName,
  ) {
    final selected = widget.current == row['id'];
    final label = group(row);
    final String title = row['title'];
    String cue = '';
    if (frequency[title]! > 1) {
      final String? db = row['database'];
      final when = DateTime.fromMicrosecondsSinceEpoch(row['modified']);
      final local = MaterialLocalizations.of(context);
      cue = db != null && sameName['$title/$db'] == 1
          ? db
          : '${local.formatShortDate(when)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(when))} · ${index + 1}';
    }
    return Column(
      key: ValueKey(row['id']),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (index == 0 || group(visible[index - 1]) != label)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 16, 8, 5),
            child: Semantics(
              header: true,
              child: Text(
                label,
                style: TextStyle(
                  color: muted(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        Semantics(
          selected: selected,
          button: true,
          child: Material(
            animationDuration: OrbitMotion.selection(context),
            color: selected ? selectionFill(context) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: _ChatTarget(
              editable: row['kept'] != true,
              edit: (choice) => edit(row, choice),
              open: () {
                if (editing) return;
                if (row['draft'] == true && widget.resume != null) {
                  widget.resume!(row);
                } else {
                  widget.onChat(row['id']);
                }
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: selected ? linkColor(context) : null,
                                fontSize: 15,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                            if (cue.isNotEmpty)
                              Text(
                                cue,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: muted(context),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (row['draft'] == true) const DraftDot(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = <String, int>{}, same = <String, int>{};
    final visible = [...rows];
    for (final item in widget.kept) {
      if (term.isNotEmpty &&
          !item['title'].toString().toLowerCase().contains(
            term.toLowerCase(),
          )) {
        continue;
      }
      if (visible.any((row) => row['id'] == item['id'])) continue;
      final index = visible.indexWhere((r) => r['modified'] < item['modified']);
      visible.insert(index < 0 ? visible.length : index, item);
    }
    for (final row in visible) {
      final String title = row['title'], key = '$title/${row["database"]}';
      titles[title] = (titles[title] ?? 0) + 1;
      same[key] = (same[key] ?? 0) + 1;
    }
    final above = Column(
      key: headerKey,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 12),
        const Row(
          children: [
            OrbitMark(),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'Orbit',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        OrbitDrawerTools(
          key: widget.toolsKey,
          openDatabases: widget.manage,
          onQuery: search,
          onSearchMode: (active) {
            if (active && scroll.hasClients) prior = scroll.offset;
            setState(() => searching = active);
            if (!active && term.isEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && scroll.hasClients && !searching) {
                  scroll.jumpTo(
                    prior.clamp(0.0, scroll.position.maxScrollExtent),
                  );
                }
              });
            }
          },
        ),
        const SizedBox(height: 6),
      ],
    );
    final below = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, color: line(context)),
        Semantics(
          button: true,
          child: OrbitInk(
            onTap: widget.settings,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
              child: Row(
                children: [
                  widget.avatar,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Settings', style: strong.copyWith(fontSize: 17)),
                        if (widget.name.isNotEmpty)
                          Text(
                            widget.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: muted(context),
                            ),
                          ),
                      ],
                    ),
                  ),
                  OrbitIcon(
                    OrbitGlyph.settings,
                    size: 21,
                    color: muted(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    final list = SliverList.builder(
      itemCount: visible.length,
      itemBuilder: (context, i) => thread(visible[i], i, visible, titles, same),
    );
    final end = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: loading
            ? const LinearProgressIndicator()
            : problem != null
            ? Column(
                children: [
                  Text(problem!),
                  TextButton(
                    onPressed: read,
                    child: const Text('Try Again'),
                  ).responsive(),
                ],
              )
            : more
            ? TextButton(
                onPressed: read,
                child: const Text('Earlier Chats'),
              ).responsive()
            : visible.isEmpty
            ? Text(
                term.isEmpty
                    ? 'Your queries and drafts will appear here.'
                    : 'No matching chats.',
                style: TextStyle(color: muted(context)),
              )
            : null,
      ),
    );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          0,
          14,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            return Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * .55),
                  child: SingleChildScrollView(
                    primary: false,
                    reverse: true,
                    child: above,
                  ),
                ),
                Expanded(
                  child: CustomScrollView(
                    controller: scroll,
                    slivers: [list, end],
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.min(108, box.maxHeight * .30),
                  ),
                  child: SingleChildScrollView(primary: false, child: below),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
