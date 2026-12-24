import 'package:flutter/material.dart';
import '../../domain/models.dart';
import '../../ui/controls.dart';
import '../../ui/orbit_controls.dart';

import '../../ui/orbit_icons.dart';

List<OrbitGlyph> ruleGlyphs(Json f) => [
  if (f['primary'] == true) OrbitGlyph.key,
  if (f['ref'] != null) OrbitGlyph.link,
  if (f['unique'] == true) OrbitGlyph.unique,
  if (f['required'] == true) OrbitGlyph.requiredValue,
];

class TableDock extends StatelessWidget {
  const TableDock({
    super.key,
    required this.label,
    required this.commit,
    this.undo,
    this.redo,
    this.historyStep = 0,

    this.editTools,
  });
  final int historyStep;
  final String label;
  final VoidCallback? commit, undo, redo;
  final Widget? editTools;

  @override
  Widget build(BuildContext context) {
    final actions =
        editTools ??
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            action(OrbitGlyph.undo, 'Undo', undo),
            action(OrbitGlyph.redo, 'Redo', redo),
          ],
        );
    final tools = Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        actions,
        if (historyStep > 0 && !still(context))
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(historyStep),
                tween: Tween(begin: .14, end: 0),
                duration: OrbitMotion.card(context),
                builder: (_, alpha, _) => DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: alpha),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    final button = primary(label, commit);
    return OrbitGlass(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(15);
            final space = editTools != null ? 104 + 5 * scale : 96.0;
            final stacked =
                box.maxWidth < space + 34 + scale * label.length * .5;
            if (stacked) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  tools,
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: button,
                  ),
                ],
              );
            }
            return Row(
              children: [
                SizedBox(width: space, child: tools),
                const SizedBox(width: 4),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: button,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
