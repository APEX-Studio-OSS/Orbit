part of 'workspace.dart';

extension _Routes on _WorkspaceState {
  Future<T?> sheet<T>(
    String title,
    Widget Function(StateSetter) body, {
    Widget? extra,
    bool showClose = true,
  }) async {
    if (!mounted) return null;
    return showOrbitSheet<T>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => OrbitSheetFrame(
          title: title,
          header: Row(
            children: [
              Expanded(child: Text(title, style: heading)),
              ?extra,
              if (showClose)
                action(OrbitGlyph.close, 'Close', () => dismissOrbitSheet(c)),
            ],
          ),
          body: body(update),
        ),
      ),
    );
  }

  Future<bool> confirm(
    String title,
    String message,
    String yes, {
    bool danger = false,
  }) async {
    if (!mounted || !foreground) return false;
    return await showOrbitSheet<bool>(
          context: context,
          builder: (c) {
            void accept() {
              if (mounted && foreground) closeOrbitSheet(c, true);
            }

            return OrbitSheetFrame(
              title: title,
              body: Text(message),
              actions: [
                cancelAction(c, autofocus: danger),
                if (danger) redButton(yes, accept) else primary(yes, accept),
              ],
            );
          },
        ) ??
        false;
  }

  Widget stack(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: children,
  );

  Future<T?> pushPage<T>(WidgetBuilder builder) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final route = OrbitMotion.page<T>(context, builder);
    final result = await Navigator.of(context).push<T>(route);
    await route.completed;
    return result;
  }

  Future<T?> uniquePage<T>(String title, WidgetBuilder builder) async {
    if (!mounted || !openPages.add(title)) return null;
    if (title == 'Databases') redraw(() {});
    try {
      return await pushPage<T>(builder);
    } finally {
      openPages.remove(title);
      if (mounted && title == 'Databases') redraw(() {});
    }
  }
}
