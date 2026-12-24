part of 'design.dart';

extension _SheetControls on DesignerState {
  Color get accent => linkColor(context);
  Color get subtle => muted(context);
  Color get danger => Theme.of(context).colorScheme.error;
  Color get highlight =>
      dark(context) ? const Color(0xff143546) : const Color(0xffe0f3fd);
  TextStyle get small => TextStyle(color: subtle, fontSize: 13, height: 1.35);
  Widget top(
    String label,
    String subtitle, {
    Widget? trailing,
    String? backLabel = 'Back',
    bool database = true,
  }) {
    final target = DatabaseLabel(widget.name);
    final detail = database
        ? subtitle
              .replaceFirst(widget.name, '')
              .replaceFirst(RegExp(r'^\s*·\s*'), '')
        : subtitle;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 16, 4),
      child: Row(
        children: [
          if (backLabel != null) ...[
            OrbitRound(child: action(OrbitGlyph.back, backLabel, back)),
            const SizedBox(width: 8),
          ],
          Expanded(
            flex: 3,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(label, style: heading)),
                if (detail.isNotEmpty)
                  Tooltip(
                    message: detail,
                    child: Text(
                      detail,
                      style: small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
          if (widget.unsaved)
            action(
              OrbitGlyph.alert,
              'Retry Saving This Draft',
              widget.flush,
              color: danger,
            ),
          if (database)
            Flexible(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: target,
              ),
            ),
          ?trailing,
        ],
      ),
    );
  }

  Widget block(List<Widget> children) => Container(
    margin: const EdgeInsets.symmetric(vertical: 8),
    decoration: BoxDecoration(
      color: panel(context),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: line(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, w) in children.indexed) ...[
            if (i > 0) Divider(height: 1, color: line(context)),
            w,
          ],
        ],
      ),
    ),
  );
  Widget note(String text, {bool bad = false, Widget? actions}) => Semantics(
    liveRegion: bad,
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 7),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: bad ? danger.withValues(alpha: .09) : highlight,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: TextStyle(
              color: bad ? danger : accent,
              fontSize: 14,
              height: 1.4,
            ),
          ),
          ?actions,
        ],
      ),
    ),
  );
  Widget label(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(3, 12, 0, 6),
    child: Text(text, style: small.copyWith(fontWeight: FontWeight.w600)),
  );
  Widget dangerButton(String text, VoidCallback? tap) => TextButton.icon(
    style: TextButton.styleFrom(foregroundColor: danger),
    onPressed: tap,
    icon: OrbitIcon(
      OrbitGlyph.trash,
      color: tap == null ? subtle : danger,
      size: 18,
    ),
    label: Text(text),
  ).responsive();
  Widget soft(String text, VoidCallback? tap, {OrbitGlyph? icon}) => TextButton(
    onPressed: tap,
    style: TextButton.styleFrom(
      foregroundColor: accent,
      disabledForegroundColor: Theme.of(context).disabledColor,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          OrbitIcon(
            icon,
            size: 17,
            color: tap == null ? Theme.of(context).disabledColor : accent,
          ),
          const SizedBox(width: 5),
        ],
        Flexible(child: Text(text, style: strong.copyWith(fontSize: 14))),
      ],
    ),
  ).responsive();
  // The enclosing Scaffold already handles IME and system insets. Use the
  // measured header and dock extents, with scrollable limits for short windows.
  Widget screen(Widget header, Widget content, Widget bottom) => LayoutBuilder(
    builder: (context, box) {
      final room = box.maxHeight;
      Widget bounded(Widget child, double fraction) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: room * fraction),
        child: SingleChildScrollView(
          primary: false,
          physics: const ClampingScrollPhysics(),
          child: child,
        ),
      );
      final grid = _view == _View.compare;
      // Leave the editing surface mounted when the keyboard opens. On
      // short, wide screens the title and actions can share the top row.
      final inline =
          room < 200 &&
          box.maxWidth >= 640 &&
          MediaQuery.textScalerOf(context).scale(14) <= 19;
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: grid
                ? math.max(930.0, fields(selected!).length * 142.0)
                : 760,
          ),
          child: _view == _View.table
              ? OrbitFrame(
                  protectTitle: true,
                  top: inline
                      ? bounded(
                          Row(
                            children: [
                              Expanded(child: header),
                              Expanded(child: bottom),
                            ],
                          ),
                          1,
                        )
                      : bounded(header, room < 240 ? .26 : .32),
                  bottom: inline
                      ? null
                      : bounded(bottom, room < 240 ? .46 : .42),
                  body: content,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bounded(header, room < 240 ? .26 : .32),
                    Expanded(child: content),
                    bounded(bottom, room < 240 ? .46 : .42),
                  ],
                ),
        ),
      );
    },
  );
}
