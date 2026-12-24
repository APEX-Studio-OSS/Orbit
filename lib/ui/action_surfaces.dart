import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/models.dart';
import 'controls.dart';
import 'orbit_controls.dart';
import 'orbit_icons.dart';
import 'panels.dart';

/// One overlay per navigator, including its exit motion. Programmatic
/// navigation (including the Android tile) can wait for its safe removal.
final _sheets = Expando<Completer<void>>();

Future<void>? activeOrbitSheet(BuildContext context) =>
    _sheets[Navigator.of(context)]?.future;

Future<T?> showOrbitSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool guarded = false,
}) async {
  if (!context.mounted) return null;
  final navigator = Navigator.of(context);
  if (_sheets[navigator] != null) return null;
  final lifetime = Completer<void>();
  _sheets[navigator] = lifetime;
  final trigger = FocusManager.instance.primaryFocus;
  ModalRoute<dynamic>? sheet;
  try {
    final result = await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      requestFocus: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x57061627),
      elevation: 0,
      showDragHandle: false,
      // Flutter's native drag can pop directly. Forms use the guarded
      // swipe below so Back, Escape, drag and the scrim all consult PopScope.
      enableDrag: !guarded,
      constraints: const BoxConstraints(maxWidth: 560),
      sheetAnimationStyle: OrbitMotion.sheetStyle(context),
      builder: (c) {
        sheet = ModalRoute.of(c);
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                dismissOrbitSheet(c),
          },
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: MediaQuery.removeViewInsets(
              context: c,
              removeBottom: true,
              // The route translates over a changing scrim. Retain the
              // painted form until its own focus, content or layout changes.
              child: RepaintBoundary(child: Builder(builder: builder)),
            ),
          ),
        );
      },
    );
    await sheet?.completed;
    final origin = trigger?.context;
    if (result == null &&
        context.mounted &&
        origin != null &&
        origin.mounted &&
        ModalRoute.isCurrentOf(origin) == true &&
        trigger!.canRequestFocus &&
        (FocusManager.instance.primaryFocus is FocusScopeNode ||
            FocusManager.instance.primaryFocus == null)) {
      trigger.requestFocus();
    }
    return result;
  } finally {
    _sheets[navigator] = null;
    lifetime.complete();
  }
}

void dismissOrbitSheet(BuildContext c) {
  if (c.mounted && ModalRoute.isCurrentOf(c) == true) {
    Navigator.of(c).maybePop();
  }
}

void closeOrbitSheet<T>(BuildContext c, [T? result]) {
  if (c.mounted && ModalRoute.isCurrentOf(c) == true) {
    Navigator.of(c).pop(result);
  }
}

class OrbitChoice<T extends Object> {
  const OrbitChoice(this.value, this.label, this.icon, {this.danger = false});
  final T value;
  final String label;
  final OrbitGlyph icon;
  final bool danger;
}

Widget orbitActions<T extends Object>(
  BuildContext c,
  List<OrbitChoice<T>> choices, {
  ValueChanged<T>? choose,
}) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (final (i, choice) in choices.indexed) ...[
      if (i != 0) Divider(height: 1, color: line(c)),
      Semantics(
        button: true,
        child: OrbitInk(
          tint: choice.danger ? Theme.of(c).colorScheme.error : null,
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (choose != null) {
              choose(choice.value);
            } else {
              closeOrbitSheet(c, choice.value);
            }
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    choice.label,
                    style: strong.copyWith(
                      fontSize: 15,
                      color: choice.danger
                          ? destructiveInk(c)
                          : Theme.of(c).colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                OrbitIcon(
                  choice.icon,
                  size: 20,
                  color: choice.danger ? destructiveInk(c) : linkColor(c),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  ],
);

Future<T?> orbitMenu<T extends Object>(
  BuildContext anchor,
  List<OrbitChoice<T>> choices, {
  required String title,
  String? description,
}) async {
  if (!anchor.mounted ||
      choices.isEmpty ||
      ModalRoute.isCurrentOf(anchor) != true) {
    return null;
  }
  final result = await showOrbitSheet<T>(
    context: anchor,
    builder: (c) => OrbitSheetFrame(
      title: title,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (description != null)
            Text(description, style: TextStyle(color: muted(c))),
          orbitActions(c, choices),
        ],
      ),
    ),
  );
  return anchor.mounted && ModalRoute.isCurrentOf(anchor) == true
      ? result
      : null;
}

Widget cancelAction(
  BuildContext c, {
  bool busy = false,
  bool autofocus = false,
}) => TextButton(
  style: TextButton.styleFrom(
    minimumSize: const Size(48, 48),
    backgroundColor: tint(c),
    foregroundColor: linkColor(c),
  ),
  autofocus: autofocus,
  onPressed: busy ? null : () => dismissOrbitSheet(c),
  child: const Text('Cancel'),
).responsive();

class OrbitSheetFrame extends StatelessWidget {
  const OrbitSheetFrame({
    super.key,
    required this.title,
    required this.body,
    this.header,
    this.actions = const [],
    this.busy,
  });

  final String title;
  final Widget? header;
  final Widget body;
  final List<Widget> actions;
  final bool? busy;

  Widget _buttons(BuildContext c) => LayoutBuilder(
    builder: (_, box) {
      if (actions.length != 2 ||
          box.maxWidth < 315 ||
          MediaQuery.textScalerOf(c).scale(15) > 18) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, action) in actions.indexed) ...[
              if (index != 0) const SizedBox(height: 8),
              action,
            ],
          ],
        );
      }
      return Row(
        children: [
          Expanded(flex: 4, child: actions.first),
          const SizedBox(width: 12),
          Expanded(flex: 5, child: actions.last),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final surface = Material(
      color: panel(context),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,

        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            // Keep the swipe handle reachable when large type or a short
            // keyboard viewport makes the form itself scrollable.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 33, 20, 14),
              child: SingleChildScrollView(
                primary: false,
                physics: const ClampingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      namesRoute: true,
                      header: true,
                      child:
                          header ??
                          Text(title, style: heading.copyWith(fontSize: 18)),
                    ),
                    const SizedBox(height: 15),
                    body,
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _buttons(context),
                    ],
                  ],
                ),
              ),
            ),
            Positioned(
              top: 11,
              child: Container(
                height: 4,
                width: 42,
                decoration: BoxDecoration(
                  color: muted(context).withValues(alpha: .32),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (busy == null) return surface;
    return _GuardedSwipe(busy: busy!, child: surface);
  }
}

class _GuardedSwipe extends StatefulWidget {
  const _GuardedSwipe({required this.busy, required this.child});
  final bool busy;
  final Widget child;
  @override
  State<_GuardedSwipe> createState() => _GuardedSwipeState();
}

class _GuardedSwipeState extends State<_GuardedSwipe> {
  double distance = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onVerticalDragStart: (_) => distance = 0,
    onVerticalDragUpdate: (event) => distance += event.delta.dy,
    onVerticalDragEnd: (event) {
      if (!widget.busy &&
          (distance > 48 || (event.primaryVelocity ?? 0) > 480)) {
        dismissOrbitSheet(context);
      }
    },
    child: widget.child,
  );
}

class OrbitNameSheet extends StatefulWidget {
  const OrbitNameSheet({
    super.key,
    required this.title,
    required this.label,
    required this.initial,
    required this.commit,
    this.submitLabel = 'Save',
    this.optional = false,
  });
  final String title, label, initial, submitLabel;
  final bool optional;
  final Future<String> Function(BuildContext, String) commit;

  @override
  State<OrbitNameSheet> createState() => _OrbitNameSheetState();
}

class _OrbitNameSheetState extends State<OrbitNameSheet> {
  late final field = TextEditingController.fromValue(editValue(widget.initial));
  final focus = FocusNode();
  bool busy = false;
  String? issue;

  @override
  void dispose() {
    field.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || ModalRoute.isCurrentOf(context) != true) return;
    setState(() {
      busy = true;
      issue = null;
    });
    try {
      final text = field.text.trim();
      if (text.isEmpty && !widget.optional) {
        throw const Problem('Enter a database name.');
      }
      final result = await widget.commit(
        context,
        text.isEmpty ? '' : projectName(text),
      );
      if (mounted) closeOrbitSheet(context, result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        issue = e is Problem
            ? e.message
            : 'Could not save this name. Try again.';
        busy = false;
      });
      focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: OrbitSheetFrame(
      busy: busy,
      title: widget.title,
      body: TextField(
        selectAllOnFocus: false,
        controller: field,
        focusNode: focus,
        autofocus: true,
        readOnly: busy,
        enableIMEPersonalizedLearning: false,
        enableSuggestions: false,
        autocorrect: false,
        smartQuotesType: SmartQuotesType.disabled,
        smartDashesType: SmartDashesType.disabled,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => submit(),
        onChanged: (_) {
          if (issue != null) setState(() => issue = null);
        },
        decoration: editorDecoration(
          context,
          label: widget.label,
          error: issue,
        ),
      ),
      actions: [
        cancelAction(context, busy: busy),
        primary(widget.submitLabel, busy ? null : submit),
      ],
    ),
  );
}
