import 'app/private_clipboard.dart';
import 'app/keyboard_rotation.dart';
import 'ui/launch.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'features/settings/notices.dart';

import 'app/workspace.dart';
import 'engine/worker.dart';
import 'ui/controls.dart';

Future<void> main() async {
  OrbitBinding();
  LicenseRegistry.addLicense(platformNotices);
  final (root, _) = await (
    documents.invokeMethod<String>('root'),
    prepareLaunchRing(),
  ).wait;

  final tile = await documents.invokeMethod<bool>('takeTile') ?? false;
  runApp(Orbit(Repository(root!), tile: tile));
}

class Orbit extends StatelessWidget {
  final Repository repository;

  final bool tile;
  const Orbit(this.repository, {super.key, this.tile = false});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Orbit',
    debugShowCheckedModeBanner: false,
    scrollBehavior: const MaterialScrollBehavior().copyWith(
      overscroll: false,
      physics: const ClampingScrollPhysics(),
    ),
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    builder: (context, child) {
      final icons = dark(context) ? Brightness.light : Brightness.dark;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: icons,
          systemNavigationBarIconBrightness: icons,
          systemNavigationBarColor: Colors.transparent,
        ),
        child: Shortcuts(
          // The standalone Android Paste key is distinct from Ctrl+V. Let
          // the focused editor own selection, clipboard access and undo.
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.paste, includeRepeats: false):
                PasteTextIntent(SelectionChangedCause.keyboard),
          },
          child: DisplayFeatureSubScreen(
            child: _UsablePane(
              child: KeyboardRotation(child: OpeningOrbit(child!)),
            ),
          ),
        ),
      );
    },
    home: Workspace(repository, tile: tile),
  );
}

/// DisplayFeatureSubScreen adjusts insets but retains the full display size.
/// Use the actual pane for breakpoints, including routes above the workspace.
class _UsablePane extends StatelessWidget {
  const _UsablePane({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => MediaQuery(
      data: MediaQuery.of(context).copyWith(size: bounds.biggest),
      child: child,
    ),
  );
}
