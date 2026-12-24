part of '../../app/workspace.dart';

extension _ThreadView on _WorkspaceState {
  Widget thread(EdgeInsets clearance) {
    if (pid.isEmpty && editor.text.isEmpty && !busy) {
      return Padding(padding: clearance, child: emptyWorkspace());
    }
    if (history.isEmpty) {
      if (busy || editor.text.isNotEmpty || !available) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: clearance,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _IdleMark(
              key: ValueKey(chat),
              visible:
                  !design && !(scaffold.currentState?.isDrawerOpen ?? false),
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: clearance,
      controller: feed,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: history.length + 1,
      itemBuilder: (_, i) => i < history.length
          ? resultRow(history[i])
          : history.length < 20
          ? const SizedBox.shrink()
          : TextButton(
              onPressed: () => safe(earlier),
              child: const Text('Earlier Queries'),
            ).responsive(),
    );
  }

  void snapshot(Grid grid) => sheet(
    '${grid.count} · Snapshot',
    (_) => stack([
      SizedBox(
        height: (MediaQuery.sizeOf(context).height * .58).clamp(144.0, 720.0),
        child: _SnapshotGrid(grid),
      ),
      if (grid.more)
        const Text('Preview truncated. Narrow the query to see more.'),
      const Text(
        'Copy includes headings and all snapshot rows. Tabs separate cells. Text is quoted and escaped. Unquoted NULL means missing.',
      ),
      gap,
      CopyControl(grid.text, label: 'Copy Result'),
    ]),
  );

  Widget resultRow(Attempt a) {
    final child = attempt(a);
    // Consume a new result on first presentation, even when its animation
    // is interrupted by scrolling, a mode switch or a reduced-motion change.
    final entering = latestResult == a.id && !still(context) && !design;
    if (latestResult == a.id) latestResult = null;
    return TweenAnimationBuilder<double>(
      key: ValueKey(a.id),
      tween: Tween(begin: entering ? 0.0 : 1.0, end: 1),
      duration: OrbitMotion.card(context),
      curve: OrbitMotion.ease,
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - t)),
          child: child,
        ),
      ),
    );
  }

  Widget attempt(Attempt a) {
    if (a.kind == 'switch') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Text(
          a.summary!,
          textAlign: TextAlign.center,
          style: TextStyle(color: muted(context)),
        ),
      );
    }
    final grid = a.summary == null ? a.result : null;
    final help = a.error == null
        ? null
        : explain(a, a.databaseId == pid && available ? tables : []);
    void reuse(String sql) =>
        offer(sql, source: a.databaseId, sourceName: a.databaseName);
    return Padding(
      key: ValueKey(a.id),
      padding: const EdgeInsets.only(top: 14, bottom: 18),
      child: stack([
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 560),
            padding: const EdgeInsets.fromLTRB(14, 0, 8, 14),
            decoration: BoxDecoration(
              color: panel(context),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: line(context)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: DatabaseLabel(
                          a.originName ?? a.databaseName ?? 'Earlier Database',
                        ),
                      ),
                    ),
                    CopyControl(
                      a.sql,
                      label: a.reusable ? 'Copy SQL' : 'Copy Record',
                      iconOnly: true,
                    ),
                  ],
                ),
                if (!a.reusable) const Text('Operation Record', style: strong),
                CodeBlock(a.sql),
              ],
            ),
          ),
        ),
        if (createdOffer?.attempt == a.id && createdOffer?.origin == pid)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: busy || switching
                  ? null
                  : () {
                      final option = createdOffer;
                      if (option?.attempt == a.id && option?.origin == pid) {
                        safe(() => chooseDatabase(option!.id, null));
                      }
                    },
              child: Text('Use ${createdOffer!.name}'),
            ).responsive(),
          ),
        gap,
        Row(
          children: [
            OrbitIcon(
              a.error != null ? OrbitGlyph.alert : OrbitGlyph.checkCircle,
              size: 18,
              color: a.error != null
                  ? Theme.of(context).colorScheme.error
                  : linkColor(context),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Semantics(
                container: true,
                liveRegion: latestResult == a.id,
                child: Text(
                  a.error != null
                      ? 'Check Your Query'
                      : a.summary ??
                            (grid != null && grid.rows.isEmpty
                                ? grid.more
                                      ? 'Row too large to preview.'
                                      : 'No rows returned'
                                : grid?.count ?? 'Complete'),
                  style: strong,
                ),
              ),
            ),
            if (grid != null &&
                grid.rows.isNotEmpty &&
                grid.rows.length <= 6 &&
                !grid.more)
              action(OrbitGlyph.expand, 'Expand Result', () => snapshot(grid)),
          ],
        ),

        if (help != null) ...[
          gap,
          Text(help.guidance),
          if (a.reusable && available)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => reuse(a.sql),
                child: const Text('Return SQL To Draft'),
              ).responsive(),
            ),
          SelectableText(a.error!),
        ],
        if (grid != null && grid.rows.isNotEmpty) ...[
          if (history.firstOrNull?.id != a.id || a.databaseId != pid)
            Text(
              'Result At Run Time',
              style: TextStyle(color: muted(context), fontSize: 13),
            ),
          Results(
            grid.rows.length <= 6
                ? grid
                : Grid(grid.columns, grid.rows.take(6).toList()),
          ),
          if (grid.more || grid.rows.length > 6)
            TextButton(
              onPressed: () => snapshot(grid),
              child: Text(
                grid.more
                    ? 'Preview truncated · Expand first ${grid.rows.length} rows'
                    : 'Expand all ${grid.rows.length} rows',
              ),
            ).responsive(),
        ],
      ]),
    );
  }

  void run() {
    if (busy) {
      if (!applying) {
        epoch++;
        cancelled = true;
        widget.repo.stop();
      }
      return;
    }
    if (editor.value.composing.isValid && !editor.value.composing.isCollapsed) {
      return;
    }
    if (editor.text.trim().isEmpty) {
      focus.requestFocus();
      return;
    }
    execute(Statement(editor.text));
  }

  Widget composer(double height) {
    if (keyboardChat == chat && foreground && focus.context == null) {
      requestTileKeyboard();
    }
    final lineHeight = MediaQuery.textScalerOf(context).scale(14) * 1.55;
    final lines = ((height - 188) / lineHeight).floor().clamp(1, 6);
    final field = Focus(
      onKeyEvent: (_, event) {
        final keys = HardwareKeyboard.instance;
        if (event.logicalKey == LogicalKeyboardKey.enter &&
            (keys.isControlPressed || keys.isMetaPressed)) {
          if (event is KeyDownEvent && !busy) run();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        selectAllOnFocus: false,
        enableIMEPersonalizedLearning: false,
        enableSuggestions: false,
        autocorrect: false,
        smartQuotesType: SmartQuotesType.disabled,
        smartDashesType: SmartDashesType.disabled,
        controller: editor,
        readOnly: busy,
        textDirection: TextDirection.ltr,
        focusNode: focus,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        minLines: 1,
        maxLines: lines,
        style: mono,

        decoration: const InputDecoration(
          hintText: 'Write SQL…',
          hintStyle: TextStyle(fontFamily: 'sans-serif', fontSize: 14),
          isCollapsed: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
    return Semantics(
      key: const ValueKey('composer'),
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 10, end: 6),
        child: field,
      ),
    );
  }
}

class _SnapshotGrid extends StatelessWidget {
  const _SnapshotGrid(this.grid);
  final Grid grid;
  @override
  Widget build(BuildContext context) {
    final numeric = <int>{
      for (var j = 0; j < grid.columns.length; j++)
        if (grid.rows.any((r) => r[j] is num) &&
            grid.rows.every((r) => r[j] == null || r[j] is num))
          j,
    };
    Widget tile(int j, Object? value, {bool label = false}) {
      final text = display(value);
      return Container(
        decoration: BoxDecoration(
          color: label ? tint(context) : panel(context),
          border: Border.all(width: .5, color: line(context)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: numeric.contains(j)
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Tooltip(
          message: text,
          child: Text(
            text,
            style: label ? strong : null,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            semanticsLabel: value == null
                ? 'Database null'
                : value == ''
                ? 'Empty Text'
                : value == 'NULL'
                ? 'Text NULL'
                : null,
          ),
        ),
      );
    }

    return SelectionArea(
      child: SheetViewport(
        signature: jsonEncode(grid.columns),
        sampleKey: grid,
        rows: grid.rows.length,
        rowId: (i) => i.toString(),
        columns: [
          for (final (j, name) in grid.columns.indexed)
            OrbitGridColumn(name, grid.rows.take(8).map((r) => display(r[j]))),
        ],
        initial: const [0, 0],
        onScroll: (_) {},
        active: null,
        deleted: (_) => false,
        draftRow: (_) => false,
        gutter: (i) => tile(-1, i < 0 ? "#" : i + 1, label: true),
        header: (j) => tile(j, grid.columns[j], label: true),
        cell: (i, j) => tile(j, grid.rows[i][j]),
      ),
    );
  }
}

class _IdleMark extends StatefulWidget {
  const _IdleMark({super.key, required this.visible});
  final bool visible;

  @override
  State<_IdleMark> createState() => _IdleMarkState();
}

class _IdleMarkState extends State<_IdleMark>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1750),
  );
  bool canPlay = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    canPlay =
        !still(context) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    syncPulse();
  }

  @override
  void didUpdateWidget(_IdleMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    syncPulse();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => syncPulse();

  void syncPulse() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (canPlay &&
        widget.visible &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed)) {
      if (!pulse.isAnimating) pulse.repeat(reverse: true);
    } else {
      pulse.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const mark = OrbitMark(size: 84);
    if (still(context) || MediaQuery.accessibleNavigationOf(context)) {
      return mark;
    }
    final night = dark(context);
    return RepaintBoundary(
      child: AnimatedBuilder(
        key: const ValueKey('idle-pulse'),
        animation: pulse,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: OrbitMotion.card(context),
          curve: OrbitMotion.ease,
          child: mark,
          builder: (_, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 8 * (1 - t)),
              child: child,
            ),
          ),
        ),
        builder: (_, child) {
          // Preserve the saturated blue satellite while tinting the neutral ink.
          final t = Curves.easeInOut.transform(pulse.value);
          final r = (night ? -.47 : -.035) * t;
          final g = (night ? -.16 : .30) * t;
          final b = (night ? -.02 : .46) * t;
          return ColorFiltered(
            colorFilter: ColorFilter.matrix([
              1 + r,
              0,
              -r,
              r,
              0,
              g,
              1,
              -g,
              g,
              0,
              b,
              0,
              1 - b,
              b,
              0,
              0,
              0,
              0,
              1,
              0,
            ]),
            child: child,
          );
        },
      ),
    );
  }
}
