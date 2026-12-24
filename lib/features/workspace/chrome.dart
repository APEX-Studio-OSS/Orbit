part of '../../app/workspace.dart';

extension _Chrome on _WorkspaceState {
  Widget _layer(Widget child, bool enabled, double opacity) => IgnorePointer(
    ignoring: !enabled,
    child: ExcludeFocus(
      excluding: !enabled,
      child: ExcludeSemantics(
        excluding: !enabled,
        child: Opacity(opacity: opacity, child: child),
      ),
    ),
  );

  Widget databaseArrival(Widget child) => TweenAnimationBuilder<double>(
    key: ValueKey(pid),
    tween: Tween(begin: databaseDirection == 0 ? 1.0 : 0.0, end: 1.0),
    curve: Curves.easeOutCubic,
    duration: OrbitMotion.card(context),
    builder: (c, t, body) => Opacity(
      opacity: .4 + .6 * t,
      child: Transform.translate(
        offset: Offset(databaseDirection * 15 * (1 - t), 0),
        child: body,
      ),
    ),
    child: child,
  );

  Widget workspaceContent(BoxConstraints box) {
    final map = design && available;
    final conversation = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 784),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: box.maxWidth < 360 ? 10 : 16,
          ),
          child: Builder(builder: (c) => thread(OrbitFrame.clearance(c))),
        ),
      ),
    );
    final canvas = available && canvasMounted ? designer() : null;
    Widget pane(
      String id,
      Widget child,
      bool enabled,
      double opacity,
      double shift,
    ) => Offstage(
      key: ValueKey(id),
      offstage: opacity == 0,
      child: TickerMode(
        enabled: opacity > 0,
        child: _layer(
          Transform.translate(
            offset: Offset(shift, 0),
            child: RepaintBoundary(child: child),
          ),
          enabled && opacity >= .58,
          opacity,
        ),
      ),
    );
    return AnimatedBuilder(
      animation: modeProgress,
      builder: (context, _) {
        final t = available ? modeProgress.value : 0.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            pane('history-layer', conversation, !map, 1 - t, -12 * t),
            if (canvas != null)
              pane('canvas-layer', canvas, map, t, 12 * (1 - t)),
          ],
        );
      },
    );
  }

  Widget workspaceHeader(bool wide) {
    final blocked =
        busy || switching || selectingDatabase || applying || editingChat;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          OrbitRound(
            diameter: 45.6,
            child: action(
              OrbitGlyph.menu,
              'Menu',
              blocked
                  ? null
                  : wide
                  ? () => redraw(() => panelVisible = !panelVisible)
                  : () => scaffold.currentState?.openDrawer(),
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 201.4),
                child: OrbitPair(
                  first: 'SQL',
                  second: 'Design',
                  secondActive: design,
                  progress: modeProgress,
                  onChanged: mode,
                ),
              ),
            ),
          ),
          OrbitRound(
            diameter: 45.6,
            child: action(
              OrbitGlyph.compose,
              'New Chat',
              blocked || changingMode ? null : newChat,
            ),
          ),
        ],
      ),
    );
  }

  Widget _databaseAnchor(bool ready) {
    final picker = available || pid.isEmpty;
    final select =
        picker &&
        ready &&
        !busy &&
        !applying &&
        !switching &&
        !selectingDatabase;
    final warning =
        saveFailed && (workspaceRetry != flush || workspaceIssue == null) ||
        (!design && hasRecovery);
    return Row(
      children: [
        Flexible(
          child: Semantics(
            key: const ValueKey('current-database'),
            label: 'Database, $name',
            button: picker ? true : null,
            onTap: select ? pickDatabase : null,
            child: ExcludeSemantics(
              child: OrbitInk(
                onTap: select ? pickDatabase : null,
                customBorder: const StadiumBorder(),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 10,
                      end: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OrbitIcon(
                          OrbitGlyph.database,
                          size: 18,
                          color: linkColor(context),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: databaseArrival(
                            Text(
                              name.isEmpty ? 'Choose Database' : name,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: linkColor(context),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        AnimatedRotation(
                          turns: openPages.contains('Databases') ? -.5 : 0,
                          duration: OrbitMotion.selection(context),
                          curve: OrbitMotion.ease,
                          child: const OrbitIcon(OrbitGlyph.down, size: 16),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (warning)
          action(
            OrbitGlyph.alert,
            saveFailed
                ? 'Draft in memory only. Keep Orbit open. Retry save'
                : 'Unsaved Statements',
            saveFailed ? flush : recoverySheet,
            color: Theme.of(context).colorScheme.error,
          ),
      ],
    );
  }

  Widget workspaceDock(BoxConstraints box) {
    final margin = box.maxHeight < 170 ? 2.0 : 8.0;
    // Only the panels and their controls interpolate. Reuse the picker and
    // feedback until workspace state (including the mode guard) changes.
    final ready = !changingMode && !loading && !switching && !selectingDatabase;
    final picker = _databaseAnchor(ready);
    final feedback = workspaceFeedback();
    // Share the idle tools across the ticks of this dock build only. Never
    // retain a move callback across sessions or an owner change.
    DesignerState? toolsOwner;
    Widget? idleTools;
    Widget designTools(DesignerState? canvas, double morph) {
      if (canvas == null) return const SizedBox(height: 48);
      if (morph != 0 || canvas.movingCard) return canvas.dockActions(morph);
      if (!identical(canvas, toolsOwner)) {
        toolsOwner = canvas;
        idleTools = canvas.dockActions(0);
      }
      return idleTools!;
    }

    final inline =
        box.maxWidth >= 640 && box.maxHeight < 200 && workspaceIssue == null;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 784,
        maxHeight: math.max(
          0,
          box.maxHeight < 190 ? box.maxHeight : box.maxHeight * .65,
        ),
      ),
      child: SingleChildScrollView(
        primary: false,
        reverse: true,
        physics: const ClampingScrollPhysics(),
        padding: EdgeInsets.symmetric(
          horizontal: box.maxWidth < 360 ? 14 : 16,
          vertical: margin,
        ),
        child: AnimatedBuilder(
          animation: modeProgress,
          child: still(context)
              ? composer(box.maxHeight)
              : AnimatedSize(
                  duration: OrbitMotion.selection(context),
                  curve: OrbitMotion.ease,
                  alignment: Alignment.bottomCenter,
                  child: composer(box.maxHeight),
                ),
          builder: (context, field) {
            final t = modeProgress.value;
            final active = design || t > 0 ? canvasKey.currentState : null;
            final canvas =
                active != null &&
                    active.mounted &&
                    active.widget.pid == pid &&
                    active.widget.chat == chat
                ? active
                : null;
            final moving = canvas?.movingCard == true && design;
            final inMap = ready && design && t >= .92 && canvas != null;
            final inSql = ready && !design && t <= .08;
            return OrbitGlass(
              key: const ValueKey('workspace-dock'),
              radius: 30 - 5 * t,
              inputFocus: focus,
              blend: t,
              Padding(
                // A 2 dp padding tween invalidated the entire canvas and
                // history at every tick, even with equal 48 dp rows.
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                child: Flex(
                  direction: inline ? Axis.horizontal : Axis.vertical,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: inline
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: inline ? 164 : null,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [picker, feedback],
                      ),
                    ),
                    Flexible(
                      flex: inline ? 1 : 0,
                      fit: inline ? FlexFit.tight : FlexFit.loose,
                      child: TweenAnimationBuilder<double>(
                        duration: OrbitMotion.card(context),
                        curve: OrbitMotion.ease,
                        tween: Tween(end: moving ? 1.0 : 0.0),
                        builder: (context, morph, _) => LayoutBuilder(
                          builder: (context, bounds) {
                            final scaler = MediaQuery.textScalerOf(context);
                            final width = bounds.maxWidth;
                            final createWidth = math.min(
                              width,
                              36 + scaler.scale(14) * 5.25,
                            );
                            final doneWidth = math.min(
                              width,
                              58 + scaler.scale(14) * 2.8,
                            );
                            final wanted =
                                createWidth + (doneWidth - createWidth) * morph;
                            final compact =
                                width <
                                math.max(
                                      198 + math.max(createWidth, doneWidth),
                                      150 + scaler.scale(13) * 3 + createWidth,
                                    ) +
                                    8;
                            final buttonHeight = math.max(
                              48.0,
                              scaler.scale(14) * 1.6 + 16,
                            );
                            final buttonWidth = 48 + (wanted - 48) * t;
                            final sql = Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: 52,
                              ),
                              child: _layer(field!, inSql, 1 - t),
                            );
                            final tools = Padding(
                              padding: EdgeInsets.only(
                                right: compact ? 0 : wanted + 8,
                                bottom: compact ? buttonHeight + 8 : 0,
                              ),
                              child: _layer(
                                designTools(canvas, morph),
                                inMap,
                                t,
                              ),
                            );
                            return Stack(
                              alignment: AlignmentDirectional.bottomEnd,
                              children: [
                                ClipRect(child: _DockBlend(t, sql, tools)),
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  width: buttonWidth,
                                  height: 48 + (buttonHeight - 48) * t,
                                  child: _primaryDockAction(
                                    t,
                                    inSql,
                                    inMap ? canvas : null,
                                    moving,
                                    morph,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _primaryDockAction(
    double t,
    bool sql,
    DesignerState? canvas,
    bool moving,
    double morph,
  ) {
    final label = moving
        ? 'Done'
        : design
        ? 'New Table'
        : applying
        ? 'Saving'
        : busy
        ? 'Stop'
        : 'Run';
    final VoidCallback? tap = design
        ? (busy || applying
              ? null
              : moving
              ? canvas?.finishMoving
              : morph > 0
              ? null
              : canvas?.startTable)
        : (!sql || applying || (!busy && editor.text.trim().isEmpty)
              ? null
              : run);
    final color = tap == null ? actionInk.withValues(alpha: .50) : actionInk;
    final control = Semantics(
      key: ValueKey('primary-$label'),
      label: label,
      button: true,
      enabled: tap != null,
      onTap: tap,
      child: ExcludeSemantics(
        child: FilledButton(
          key: ValueKey((chat, pid, moving)),
          onPressed: tap,
          style: FilledButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(48, 48),
            disabledBackgroundColor: actionColor(
              context,
            ).withValues(alpha: .58),
            backgroundColor: actionColor(context),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: 1 - t,
                child: OrbitSwap(
                  identity: busy,
                  child: OrbitIcon(
                    busy ? OrbitGlyph.stop : OrbitGlyph.run,
                    size: 21,
                    color: color,
                  ),
                ),
              ),
              Opacity(
                opacity: t,
                child: ClipRect(
                  child: Align(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.rotate(
                          angle: math.pi * .5 * (morph - (moving ? 1 : 0)),
                          child: OrbitIcon(
                            moving ? OrbitGlyph.check : OrbitGlyph.plus,
                            size: 18,
                            color: color,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Opacity(
                            opacity: ((t - .72) / .28).clamp(0.0, 1.0),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                moving ? 'Done' : 'New Table',
                                maxLines: 1,
                                style: TextStyle(
                                  color: color,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ).responsive(),
      ),
    );
    return design
        ? control
        : Tooltip(message: label, excludeFromSemantics: true, child: control);
  }
}

// Measure both rows at their final widths. Only the surface height changes
// during a reversal, so a multiline field doesn't rewrap on every tick.
class _DockBlend extends MultiChildRenderObjectWidget {
  _DockBlend(this.position, Widget sql, Widget tools)
    : super(children: [sql, tools]);
  final double position;

  @override
  _DockRender createRenderObject(BuildContext context) => _DockRender(position);

  @override
  void updateRenderObject(BuildContext context, _DockRender renderObject) {
    renderObject.position = position;
  }
}

class _DockParentData extends ContainerBoxParentData<RenderBox> {}

class _DockRender extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        >,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  _DockRender(this._position);
  double _position;
  set position(double next) {
    if (_position == next) return;
    _position = next;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ContainerBoxParentData<RenderBox>) {
      child.parentData = _DockParentData();
    }
  }

  @override
  void performLayout() {
    final sql = firstChild!, tools = lastChild!;
    final row = BoxConstraints.tightFor(width: constraints.maxWidth);
    sql.layout(row, parentUsesSize: true);
    tools.layout(row, parentUsesSize: true);
    final from = math.max(48.0, sql.size.height);
    final to = math.max(48.0, tools.size.height);
    size = constraints.constrain(
      Size(constraints.maxWidth, from + (to - from) * _position),
    );
    for (final child in [sql, tools]) {
      (child.parentData! as BoxParentData).offset = Offset(
        0,
        (size.height - child.size.height) / 2,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
