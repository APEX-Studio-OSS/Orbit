import 'package:flutter/material.dart';

import '../../domain/models.dart';
import '../../ui/controls.dart';
import '../../ui/orbit_icons.dart';

import 'notices.dart';

Widget _mark(double size) => ExcludeSemantics(
  child: SizedBox.square(
    dimension: size,
    child: const FittedBox(child: OrbitMark()),
  ),
);

class AboutSection extends StatefulWidget {
  const AboutSection({super.key, required this.info, required this.launch});
  final Future<Json?> info;
  final Future<void> Function(String key) launch;
  @override
  State<AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<AboutSection> {
  final licenses = FocusNode();
  final expanded = <String>{};
  bool opening = false;

  @override
  void dispose() {
    licenses.dispose();
    super.dispose();
  }

  Future<void> openLicenses() async {
    if (opening) return;
    opening = true;
    try {
      await showOrbitLicenses(context, load: readOrbitNotices);
    } finally {
      opening = false;
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        licenses.requestFocus();
      }
    }
  }

  Future<void> openResource(String key, String? url) async {
    if (opening) return;
    if (key == 'licenses') return openLicenses();
    opening = true;
    try {
      if (expanded.remove(key)) setState(() {});
      await widget.launch(key);
    } catch (_) {
      if (mounted) setState(() => expanded.add(key));
    } finally {
      opening = false;
    }
  }

  Widget fallback(String key, String? address) {
    final url =
        address ??
        (key == 'studio'
            ? 'https://apexstudiooss.com/'
            : 'https://apexstudiooss.com/store/orbit/$key/');
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: const Text(
              'Couldn’t open a browser. You can copy the link instead.',
            ),
          ),
          CopyControl(url, label: 'Copy Link'),
        ],
      ),
    );
  }

  Widget resource(OrbitGlyph glyph, String title, String key, {String? url}) {
    final local = key == 'licenses';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          focusNode: local ? licenses : null,
          minTileHeight: 56,
          minLeadingWidth: 22,
          horizontalTitleGap: 12,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          leading: OrbitIcon(glyph, size: 20, color: linkColor(context)),
          title: Text(title),
          trailing: OrbitIcon(
            local ? OrbitGlyph.forward : OrbitGlyph.external,
            size: 18,
          ),
          onTap: () => openResource(key, url),
        ).responsive(),
        if (expanded.contains(key)) fallback(key, url),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json?>(
    future: widget.info,
    builder: (context, snapshot) {
      final info = snapshot.data;
      final links = info?['links'] as Map? ?? const {};
      final divider = Divider(
        height: 1,
        color: line(context),
        indent: 16,
        endIndent: 16,
      );
      final version = info?['version'], build = info?['code'];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Semantics(header: true, child: const Text('About', style: strong)),
          const SizedBox(height: 4),
          OrbitInk(
            onTap: () => openResource('studio', links['studio']),
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  _mark(48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ORBIT', style: strong),
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: 'Built By '),
                              TextSpan(
                                text: 'APEX Studio',
                                style: strong.copyWith(
                                  color: linkColor(context),
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded.contains('studio')) fallback('studio', links['studio']),
          const SizedBox(height: 4),
          Surface(
            Column(
              children: [
                resource(
                  OrbitGlyph.privacy,
                  'Privacy Policy',
                  'privacy',
                  url: links['privacy'],
                ),
                divider,
                resource(
                  OrbitGlyph.help,
                  'Help & Support',
                  'support',
                  url: links['support'],
                ),
                divider,
                resource(
                  OrbitGlyph.document,
                  'Terms & Conditions',
                  'terms',
                  url: links['terms'],
                ),
                divider,
                resource(OrbitGlyph.column, 'Licenses', 'licenses'),
                divider,
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Expanded(
                        child: bool.fromEnvironment('ORBIT_INTERNAL_REVIEW')
                            ? Tooltip(
                                message: 'Internal review (TEST-ONLY)',
                                child: Text('Orbit For Android'),
                              )
                            : Text('Orbit For Android'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          version == null
                              ? 'Version unavailable'
                              : '$version${build == null ? "" : " ($build)"}',
                          textAlign: TextAlign.end,
                          style: TextStyle(color: muted(context)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
