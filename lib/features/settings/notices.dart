import 'dart:convert';
import '../../ui/settings_page.dart';
import 'dart:async';
import '../../ui/orbit_controls.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../ui/controls.dart';
import '../../ui/orbit_icons.dart';

/// Flutter's registry supplies the engine and Dart package notices. Platform
/// and standalone native sources also carry material outside pub packages.
Stream<LicenseEntry> platformNotices() async* {
  const files = <String, List<String>>{
    'dart': ['Dart SDK'],
    'material-icons': ['Material Icons'],
    'apache-2': ['Roboto'],
  };
  for (final item in files.entries) {
    yield LicenseEntryWithLineBreaks(
      item.value,
      await rootBundle.loadString('assets/notices/${item.key}.txt'),
    );
  }
  final manifest =
      jsonDecode(await rootBundle.loadString('assets/notices/versions.json'))
          as Map;
  final names = (manifest['native'] as Map).keys.cast<String>();
  for (final isAndroid in [true, false]) {
    final file = isAndroid ? 'androidx' : 'apache-2';
    yield LicenseEntryWithLineBreaks(
      names.where((name) => name.startsWith('androidx.') == isAndroid).toList(),
      await rootBundle.loadString('assets/notices/$file.txt'),
    );
  }
  yield const LicenseEntryWithLineBreaks(
    ['SQLite Core'],
    '''SQLite 3.55.0 · Public domain

The author disclaims copyright to this source code. In place of
a legal notice, here is a blessing:

   May you do good and not evil.
   May you find forgiveness for yourself and forgive others.
   May you share freely, never taking more than you give.''',
  );
}

String _label(String text) {
  final head = text.trimLeft();
  if (head.startsWith('SQLite 3.55.0 · Public domain')) return 'Public domain';
  if (head.startsWith('Attribution 4.0 International')) return 'CC BY 4.0';
  if (RegExp(r'^Apache License\s+Version 2\.0').hasMatch(head)) {
    return 'Apache 2.0';
  }
  if (text.length > 4500) return 'License And Notices';
  if (head.startsWith('MIT License') ||
      head.contains(
            'Permission is hereby granted, free of charge, to any person obtaining a copy',
          ) &&
          head.contains('deal in the Software without restriction') &&
          head.contains('THE SOFTWARE IS PROVIDED "AS IS"')) {
    return 'MIT';
  }
  if (head.contains('Redistribution and use in source and binary forms') &&
      head.contains('Neither the name') &&
      head.contains('may be used to endorse')) {
    return 'BSD 3-Clause';
  }
  return 'License And Notices';
}

Stream<OrbitNotice> readOrbitNotices() async* {
  var count = 0;
  // main registers platformNotices with this registry exactly once.
  await for (final entry in LicenseRegistry.licenses) {
    yield OrbitNotice.fromRegistry(entry);
    if (++count % 50 == 0) await Future<void>.delayed(Duration.zero);
  }
}

enum OrbitLicenseGroup {
  flutter('Flutter & Dart', OrbitGlyph.code),
  android('Android', OrbitGlyph.settings),
  database('Databases', OrbitGlyph.database),
  graphics('Graphics & Text', OrbitGlyph.photo),
  other('Other Libraries', OrbitGlyph.column);

  const OrbitLicenseGroup(this.label, this.icon);
  final String label;
  final OrbitGlyph icon;
}

class OrbitNotice {
  const OrbitNotice({
    required this.packages,
    required this.text,
    this.label,
    this.group,
  });

  final List<String> packages;
  final String text;
  final String? label;
  final OrbitLicenseGroup? group;

  factory OrbitNotice.fromRegistry(LicenseEntry entry) {
    // The common Flutter entry supplies the original hard-wrapped text.
    // For custom collectors exposing paragraphs only, retain the text of
    // every paragraph and reproduce indentation for indented paragraphs.
    final raw = entry is LicenseEntryWithLineBreaks
        ? entry.text
        : entry.paragraphs
              .map((p) {
                final prefix = p.indent > 0 ? '  ' * p.indent : '';
                return prefix + p.text;
              })
              .join('\n\n');
    return OrbitNotice(
      packages: entry.packages.toList(),
      text: raw,
      label: _label(raw),
    );
  }
}

typedef OrbitNoticeLoader = Stream<OrbitNotice> Function();

Future<void> showOrbitLicenses(
  BuildContext context, {
  required OrbitNoticeLoader load,
}) => _open(context, _LicenseBrowser(load: load));
Future<void> _open(BuildContext context, Widget page) async {
  final route = OrbitMotion.page<void>(context, (_) => page);
  await Navigator.of(context).push<void>(route);
  await route.completed;
}

/// Join only hard wraps in prose. Keep paragraph boundaries, indentation,
/// headings, URLs, list markers and copyright lines intact.
String noticeProse(String raw) {
  final lines = raw.split('\n');
  final output = StringBuffer();
  final start = RegExp(
    r'^(?:[A-Za-z]\)|[0-9]+\.|[-*•]|Copyright|https?:|©|[A-Z ]{6,}$)',
  );
  for (final (i, line) in lines.indexed) {
    if (i > 0) {
      final last = lines[i - 1];
      final soft =
          last.length >= 42 &&
          !last.startsWith(' ') &&
          !last.endsWith(':') &&
          line.isNotEmpty &&
          line.trimLeft() == line &&
          !start.hasMatch(line) &&
          !start.hasMatch(last);
      output.write(soft ? ' ' : '\n');
    }
    output.write(line);
  }
  return output.toString();
}

class _Body {
  _Body(this.text);
  final String text;
  final names = <String>{};
}

class _Package {
  _Package(this.name, this.group);
  final String name;
  OrbitLicenseGroup group;
  final notices = <_Body, Set<String>>{};
}

class _Index {
  // Only exact string equality shares a body. Even a one-character change
  // to a copyright line, exception, or version keeps the notice distinct.
  final bodies = <String, _Body>{};
  final packages = <String, _Package>{};
  bool incomplete = false;

  void add(OrbitNotice entry) {
    final body = bodies.putIfAbsent(entry.text, () => _Body(entry.text));
    final label = entry.label?.trim() ?? '';
    final names = entry.packages.isEmpty ? const [''] : entry.packages;
    if (entry.text.trim().isEmpty) incomplete = true;
    for (final name in names) {
      if (name.trim().isEmpty) incomplete = true;
      final component = packages.putIfAbsent(
        name,
        () => _Package(name, entry.group ?? OrbitLicenseGroup.other),
      );
      if (entry.group != null) component.group = entry.group!;
      body.names.add(name);
      final labels = component.notices.putIfAbsent(body, () => <String>{});
      if (label.isNotEmpty) labels.add(label);
    }
  }

  List<_Package> get sorted => packages.values.toList()
    ..sort((a, b) {
      final diff = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return diff == 0 ? a.name.compareTo(b.name) : diff;
    });
}

class _LicenseBrowser extends StatefulWidget {
  const _LicenseBrowser({required this.load});
  final OrbitNoticeLoader load;

  @override
  State<_LicenseBrowser> createState() => _LicenseBrowserState();
}

class _LicenseBrowserState extends State<_LicenseBrowser> {
  StreamSubscription<OrbitNotice>? _source;
  List<_Package> _packages = const [];
  Map<String, String> _versions = {};
  bool _busy = true;
  bool _incomplete = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _read();
    rootBundle.loadString('assets/notices/versions.json').then((s) {
      final data = jsonDecode(s);
      if (mounted) {
        setState(
          () => _versions = Map<String, String>.from({
            ...data['packages'],
            ...data['native'],
          }),
        );
      }
    });
  }

  void _read() {
    final generation = ++_generation;
    final index = _Index();
    _source?.cancel();
    void finish() {
      if (!mounted || generation != _generation) return;
      // Keep previously obtained records on a partial retry.
      final failed = index.incomplete || index.packages.isEmpty;
      if (failed) {
        for (final p in _packages) {
          for (final item in p.notices.entries) {
            final Iterable<String> tags = item.value.isEmpty
                ? const ['']
                : item.value;
            for (final tag in tags) {
              index.add(
                OrbitNotice(
                  packages: [p.name],
                  group: p.group,
                  text: item.key.text,
                  label: tag,
                ),
              );
            }
          }
        }
      }
      setState(() {
        _packages = index.sorted;
        _busy = false;
        _incomplete = failed;
      });
    }

    try {
      _source = widget.load().listen(
        index.add,
        onError: (Object _) {
          index.incomplete = true;
        },
        onDone: finish,
      );
    } catch (_) {
      index.incomplete = true;
      finish();
    }
  }

  @override
  void dispose() {
    _generation++;
    _source?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPage('Open Source Licenses', [
      if (_busy) const LinearProgressIndicator(),
      if (_incomplete) _retry(),
      for (final package in _packages) _row(package),
    ]);
  }

  Widget _row(_Package package) {
    final name = package.name.trim().isEmpty
        ? 'Unlisted component'
        : package.name;
    final version = _versions[package.name];
    final labels = package.notices.values.expand((v) => v).toSet();
    final colors = Theme.of(context).colorScheme;
    Widget line(String text, TextStyle style) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      primary: false,
      child: Text(text, style: style, softWrap: false),
    );
    return OrbitInk(
      key: ValueKey(('package', package.name)),
      onTap: () => _open(
        context,
        SettingsPage('License Details', [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            primary: false,
            child: SelectableText(name, style: heading),
          ),
          if (version != null) Text(version),
          for (final body in package.notices.keys)
            _notice(body, package.name, colors),
        ]),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line(name, strong),
            if (version != null)
              line(version, TextStyle(fontSize: 13, color: muted(context))),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final label in labels)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: linkColor(context).withValues(alpha: .09),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(color: linkColor(context), fontSize: 12),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _notice(_Body body, String selected, ColorScheme colors) {
    final others =
        body.names.where((n) => n != selected && n.trim().isNotEmpty).toList()
          ..sort();
    return Container(
      key: ObjectKey(body),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (body.text.trim().isNotEmpty)
            SelectableText(
              noticeProse(body.text),
              key: PageStorageKey(('notice-text', body)),
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 14,
                height: 1.55,
                color: colors.onSurface,
              ),
            )
          else
            const Text('This notice could not be loaded.'),
          if (others.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SelectableText(
                'Also applies to ${others.length == 1 ? others.first : "${others.take(others.length - 1).join(', ')} and ${others.last}"}',
                key: PageStorageKey(('related-packages', body)),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _retry() => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        children: [
          Text(
            _packages.isEmpty
                ? 'Couldn’t load the offline licenses.'
                : 'Some notices couldn’t be loaded.',
          ),
          TextButton(
            onPressed: () {
              setState(() => _busy = true);
              _read();
            },
            child: const Text('Try Again'),
          ).responsive(),
        ],
      ),
    ),
  );
}
