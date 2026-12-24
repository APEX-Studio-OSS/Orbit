import 'package:flutter/material.dart';

import 'controls.dart';
import 'orbit_icons.dart';

Color selectionFill(BuildContext context) =>
    dark(context) ? const Color(0xff15364a) : const Color(0xffdff3ff);
Color destructiveInk(BuildContext context) =>
    dark(context) ? const Color(0xffff969d) : const Color(0xffab3038);

class OrbitPanel extends StatelessWidget {
  const OrbitPanel(this.children, {super.key, this.padding = EdgeInsets.zero});
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    final border = line(context);
    return Material(
      color: panel(context),
      elevation: dark(context) ? 0 : 1,
      shadowColor: const Color(0x15101923),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(19),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, w) in children.indexed) ...[
              if (i > 0) Divider(color: border, height: 1, indent: 14),
              w,
            ],
          ],
        ),
      ),
    );
  }
}

class OrbitRow extends StatelessWidget {
  const OrbitRow(
    this.icon,
    this.title,
    this.tap, {
    super.key,
    this.caption,
    this.trailing = OrbitGlyph.forward,
  });
  final OrbitGlyph icon, trailing;
  final String title;
  final String? caption;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) {
    final color = linkColor(context);
    return OrbitInk(
      onTap: tap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              OrbitIcon(icon, color: color, size: 21),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: strong.copyWith(fontSize: 15)),
                    if (caption != null)
                      Text(
                        caption!,
                        style: TextStyle(fontSize: 13, color: muted(context)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OrbitIcon(trailing, size: 18, color: muted(context)),
            ],
          ),
        ),
      ),
    );
  }
}

class SearchPill extends StatelessWidget {
  const SearchPill(this.label, this.controller, this.onChange, {super.key});
  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChange;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const style = TextStyle(fontSize: 15);
      // The empty field has a leading icon, one icon gap and end padding.
      final measure = TextPainter(
        text: TextSpan(
          text: label,
          style: Theme.of(context).textTheme.bodyLarge!.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final compact =
          measure.width + kMinInteractiveDimension + 8 + 14 >
          constraints.maxWidth;
      measure.dispose();
      return ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, child) {
          const shape = OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(28)),
            borderSide: BorderSide.none,
          );
          return TextField(
            selectAllOnFocus: false,
            enableIMEPersonalizedLearning: false,
            enableSuggestions: false,
            autocorrect: false,
            smartQuotesType: SmartQuotesType.disabled,
            smartDashesType: SmartDashesType.disabled,
            controller: controller,
            onChanged: onChange,
            textInputAction: TextInputAction.search,

            style: style,
            decoration: InputDecoration(
              hint: Text(
                compact ? 'Search' : label,
                semanticsLabel: label,
                maxLines: 1,
              ),
              fillColor: tint(context),
              filled: true,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 14,
                horizontal: 14,
              ),
              border: shape,
              prefixIcon: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: OrbitIcon(
                  OrbitGlyph.search,
                  color: muted(context),
                  size: 20,
                ),
              ),
              suffixIcon: value.text.isEmpty
                  ? null
                  : action(OrbitGlyph.close, 'Clear Search', () {
                      controller.clear();
                      onChange('');
                      FocusScope.of(context).unfocus();
                    }),
            ),
          );
        },
      );
    },
  );
}

class PageFrame extends StatelessWidget {
  const PageFrame(this.title, this.body, {super.key, this.trailing});
  final String title;
  final Widget body;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: OrbitFrame(
            protectTitle: true,
            top: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(12, 6, 16, 6),
              child: Row(
                children: [
                  OrbitRound(
                    child: action(
                      OrbitGlyph.back,
                      'Back',
                      () => Navigator.of(context).maybePop(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(title, style: heading),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
            body: body,
          ),
        ),
      ),
    ),
  );
}

Widget redButton(String label, VoidCallback? tap) => FilledButton(
  style: FilledButton.styleFrom(
    minimumSize: const Size(48, 48),
    backgroundColor: const Color(0xffb62e3a),
    foregroundColor: Colors.white,
  ),
  onPressed: tap,
  child: Text(label, textAlign: TextAlign.center),
).responsive();
