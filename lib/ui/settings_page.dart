import 'package:flutter/material.dart';

import 'controls.dart';
import 'orbit_icons.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.title, this.children, {super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 664),
          child: OrbitFrame(
            protectTitle: true,
            top: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: Row(
                children: [
                  OrbitRound(
                    child: Transform.flip(
                      flipX: Directionality.of(context) == TextDirection.rtl,
                      child: action(
                        OrbitGlyph.back,
                        MaterialLocalizations.of(context).backButtonTooltip,
                        () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Semantics(
                      header: true,
                      namesRoute: true,
                      child: Text(
                        title,
                        style: heading,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            body: Builder(
              builder: (context) {
                final padding =
                    OrbitFrame.clearance(context) +
                    const EdgeInsets.fromLTRB(18, 0, 18, 28);
                // Long offline notices should mount only their visible items.
                if (children.length > 20) {
                  return ListView.builder(
                    key: PageStorageKey(title),
                    padding: padding,
                    physics: const ClampingScrollPhysics(),
                    itemCount: children.length,
                    itemBuilder: (_, i) => children[i],
                  );
                }
                return SingleChildScrollView(
                  key: PageStorageKey(title),
                  padding: padding,
                  physics: const ClampingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
