part of 'design.dart';

Matrix4 _matrix(double x, double y, double scale) => Matrix4.identity()
  ..translateByDouble(x, y, 0, 1)
  ..scaleByDouble(scale, scale, scale, 1);

extension _Canvas on DesignerState {
  Offset position(String id) {
    final List? p = positions[id];
    return p == null
        ? const Offset(36, 20)
        : Offset(p.first.toDouble(), p.last.toDouble());
  }

  Rect bounds(String id) {
    final n = fields(id).length;
    return displayedPosition(id) &
        Size(
          width,
          headerHeight +
              6 +
              fieldHeight * (expanded.contains(id) ? n : math.min(n, 6)) +
              (n > 6 ? 48 : 0),
        );
  }

  void _place() {
    final taken = <Rect>[
      for (final id in ids)
        if (positions[id] != null) bounds(id),
    ];
    for (final id in ids) {
      if (positions[id] != null) continue;
      var y = 20.0;
      final x = taken.length.isEven ? 38.0 : 106.0;
      final size = bounds(id).size;
      for (final rect in taken..sort((a, b) => a.top.compareTo(b.top))) {
        if (rect.inflate(30).overlaps(Offset(x, y) & size)) {
          y = rect.bottom + 36;
        }
      }
      positions[id] = [x, y];
      taken.add(bounds(id));
    }
  }

  void _animate() {
    camera.value = Matrix4Tween(
      begin: start,
      end: end,
    ).transform(OrbitMotion.settle.transform(motion.value));
  }

  void moveCamera(Matrix4 next, {bool animate = true}) {
    hasCamera = true;
    motion.stop();
    final duration = OrbitMotion.focusTable(context);
    if (!animate || duration == Duration.zero) {
      camera.value = next;
      publish();
      return;
    }
    start = camera.value.clone();
    end = next;
    // Gesture updates replace this target as soon as a pan begins.
    publish(cameraTarget: next);
    motion.duration = duration;
    motion.forward(from: 0);
  }

  void fit({bool animate = true}) {
    if (ids.isEmpty || viewport.isEmpty) return;
    _place();
    var area = ids.map(bounds).reduce((a, b) => a.expandToInclude(b));
    for (final line in allLinks()) {
      for (final point in line.wire.points) {
        area = area.expandToInclude(Rect.fromCircle(center: point, radius: 22));
      }
    }
    final margin = math.min(24.0, viewport.shortestSide * .075);
    final s = math
        .min(
          (viewport.width - 2 * margin) / area.width,
          (viewport.height - 2 * margin) / area.height,
        )
        .clamp(.01, 1.10);
    final p = viewport.center(viewportOrigin) - area.center * s;
    moveCamera(_matrix(p.dx, p.dy, s), animate: animate);
  }

  void scale(double factor) {
    final center = viewport.center(viewportOrigin);
    final s = (zoom * factor).clamp(.01, 3.0);
    final p = center - camera.toScene(center) * s;
    moveCamera(_matrix(p.dx, p.dy, s));
  }

  Offset displayedPosition(String id) {
    final accepted = position(id);
    if (id != travelling || travelClock.isCompleted) return accepted;
    return Offset.lerp(
      travelOrigin,
      accepted,
      Curves.easeOut.transform(travelClock.value),
    )!;
  }

  bool nudge(String id, Offset delta, {bool step = false}) {
    if (!mounted || _view != _View.map || !ids.contains(id)) return false;
    final from = position(id);
    final p = from + delta;
    final next = Offset(p.dx.clamp(30.0, 48000.0), p.dy.clamp(12.0, 130000.0));
    if (next == from) return false;
    final now = displayedPosition(id);
    hasCamera = true;
    positions[id] = [next.dx, next.dy];
    routeKey = null;
    travelling = id;
    travelOrigin = now;
    if (step && !still(context)) {
      travelClock.forward(from: 0);
    } else {
      travelClock.value = 1;
    }
    if (step) {
      timer?.cancel();
      timer = Timer(const Duration(milliseconds: 145), publish);
    }
    return true;
  }

  Widget grip(String id) => GestureDetector(
    onPanStart: (_) {
      if (moving != null) finishMoving();
      motion.stop();
      repaint(() => selected = id);
    },
    onPanUpdate: (e) => nudge(id, e.delta),
    onPanEnd: (_) {
      publish();
    },
    onPanCancel: publish,
    child: action(OrbitGlyph.grip, 'Move ${title(id)}', () {
      if (moving == id) {
        finishMoving();
        return;
      }
      repaint(() {
        moving = id;
        selected = id;
      });
    }, color: muted(context)),
  );

  Widget mapView() => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      width = (296 + math.max(0.0, scaler.scale(14) - 14) * 10).clamp(
        296.0,
        420.0,
      );
      // Bounds, link midpoints, hit regions and Fit use the same metrics.
      fieldHeight = math.max(
        54,
        scaler.scale(14) * 1.4 + scaler.scale(12) * 2.65 + 6,
      );
      headerHeight = math.max(48, scaler.scale(13) * 3.1 + 8);
      _place();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, space) {
                final clearance = OrbitFrame.clearance(context);
                viewportOrigin = Offset(0, clearance.top);
                viewport = Size(
                  space.maxWidth,
                  math.max(0, space.maxHeight - clearance.vertical),
                );
                final cards = ids;
                // Position/camera frames move the existing card subtrees.
                // A real edit invalidates this cache with the enclosing layout.
                final pictures = <String, Widget>{};
                if (!hasCamera &&
                    !fitQueued &&
                    cards.isNotEmpty &&
                    !viewport.isEmpty) {
                  fitQueued = true;
                  later(() {
                    fitQueued = false;
                    if (!hasCamera && _view == _View.map) fit(animate: false);
                  });
                }
                return SizedBox.expand(
                  child: ClipRect(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _Dots(camera, line(context)),
                          ),
                        ),
                        if (cards.isEmpty)
                          Padding(
                            padding: clearance,
                            child: Center(
                              child: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OrbitIcon(
                                      OrbitGlyph.table,
                                      size: 38,
                                      color: linkColor(context),
                                    ),
                                    gap,
                                    const Text(
                                      'Create Your First Table',
                                      style: heading,
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          Positioned.fill(
                            child: InteractiveViewer(
                              constrained: false,
                              minScale: .01,
                              maxScale: 3,
                              transformationController: camera,
                              boundaryMargin: const EdgeInsets.all(
                                double.infinity,
                              ),
                              onInteractionStart: (_) {
                                hasCamera = true;
                                motion.stop();
                              },
                              onInteractionUpdate: (_) => defer(),
                              onInteractionEnd: (_) => publish(),
                              child: SizedBox(
                                width: 50000,
                                height: 140000,
                                child: ListenableBuilder(
                                  listenable: Listenable.merge([
                                    camera,
                                    travelClock,
                                  ]),
                                  builder: (context, _) {
                                    final window = Rect.fromPoints(
                                      camera.toScene(viewportOrigin),
                                      camera.toScene(
                                        viewport.bottomRight(viewportOrigin),
                                      ),
                                    );
                                    final area = window.inflate(64);
                                    final available = ids.toSet();
                                    final visible = cards
                                        .where(
                                          (id) =>
                                              available.contains(id) &&
                                              bounds(id).overlaps(area),
                                        )
                                        .toList();
                                    if (visible.remove(selected)) {
                                      visible.add(selected!);
                                    }
                                    final links = routes(area);
                                    final targets = <Rect>[];
                                    Rect handle(_RouteLine line) {
                                      final center = visibleRelationshipHandle(
                                        points: line.wire.points,
                                        preferred: line.mid,
                                        viewport: window,
                                        obstacles: visible
                                            .map(bounds)
                                            .followedBy(targets),
                                      );
                                      final rect = Rect.fromCenter(
                                        center: center,
                                        width: 48,
                                        height: 48,
                                      );
                                      targets.add(rect);
                                      return rect;
                                    }

                                    return Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Positioned.fill(
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTapUp: (e) => inspectWire(
                                              e.localPosition,
                                              links,
                                            ),
                                          ),
                                        ),
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: RepaintBoundary(
                                              child: CustomPaint(
                                                painter: RelationshipLayer(
                                                  wires: links
                                                      .map((l) => l.wire)
                                                      .toList(),
                                                  color: linkColor(context),
                                                  highlight: linkColor(context),
                                                  surface: panel(context),
                                                  zoom: zoom,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        for (final id in visible)
                                          Positioned.fromRect(
                                            key: ValueKey(id),
                                            rect: bounds(id),
                                            child: RepaintBoundary(
                                              child: pictures.putIfAbsent(
                                                id,
                                                () => mapCard(
                                                  id,
                                                  cards.indexOf(id),
                                                ),
                                              ),
                                            ),
                                          ),
                                        for (final l in links)
                                          Positioned.fromRect(
                                            rect: handle(l),
                                            child: Tooltip(
                                              message:
                                                  '${title(l.source)}.${l.field['name']} references '
                                                  '${title(l.target)}.${l.key['name']}',
                                              child: Semantics(
                                                button: true,
                                                child: OrbitInk(
                                                  onTap: () => readLink(l),
                                                  borderRadius:
                                                      BorderRadius.circular(24),
                                                  child: Center(
                                                    child: Container(
                                                      width: 32,
                                                      height: 28,
                                                      decoration: BoxDecoration(
                                                        color: panel(context),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              15,
                                                            ),
                                                        border: Border.all(
                                                          color: line(context),
                                                        ),
                                                      ),
                                                      child: Center(
                                                        child: OrbitIcon(
                                                          OrbitGlyph.link,
                                                          size: 16,
                                                          color: linkColor(
                                                            context,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        if (error != null)
                          PositionedDirectional(
                            start: 16,
                            end: 16,
                            top: clearance.top + 4,
                            child: Semantics(
                              liveRegion: true,
                              child: Surface(
                                ListTile(
                                  title: Text(
                                    error!,
                                    style: TextStyle(color: danger),
                                  ),
                                  trailing: action(
                                    OrbitGlyph.close,
                                    'Dismiss',
                                    () => repaint(() => error = null),
                                  ),
                                ),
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
        ],
      );
    },
  );

  Widget mapActions(double progress) {
    final id = moving;
    final session = movementSession;
    final owner = (widget.chat, widget.pid, widget.revision, widget.session);
    bool current() =>
        mounted &&
        id != null &&
        moving == id &&
        selected == id &&
        movementSession == session &&
        owner == (widget.chat, widget.pid, widget.revision, widget.session) &&
        !widget.writing &&
        _view == _View.map &&
        ModalRoute.of(context)?.isCurrent != false &&
        activeOrbitSheet(context) == null &&
        ids.contains(id);
    final arrows = id != null;
    final children = arrows
        ? [
            for (final item in _directions)
              _MoveButton(
                key: ValueKey((session, item.$2)),
                state: this,
                direction: item,
                move: (delta) => current() && nudge(id, delta, step: true),
              ),
          ]
        : <Widget>[
            action(OrbitGlyph.minus, 'Zoom Out', () => scale(.83)),
            ValueListenableBuilder(
              valueListenable: camera,
              builder: (context, _, _) => Text(
                '${(zoom * 100).round()}%',
                style: TextStyle(fontSize: 13, color: muted(context)),
              ),
            ),
            action(OrbitGlyph.plus, 'Zoom In', () => scale(1.2)),
            action(
              OrbitGlyph.fit,
              'Fit All Tables',
              ids.isEmpty ? null : () => fit(),
            ),
          ];
    return LayoutBuilder(
      builder: (context, box) {
        final twoRows = box.maxWidth < 192;
        final side = twoRows
            ? 0.0
            : math.min(3.0, math.max(0.0, (box.maxWidth - 192) / 2)) * progress;
        final height = math.max(
          48.0,
          MediaQuery.textScalerOf(context).scale(14) * 1.6 + 16,
        );
        final maxWidth = arrows && twoRows ? 96.0 : box.maxWidth;
        return Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth, minHeight: height),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tint(context),
                borderRadius: BorderRadius.circular(twoRows ? 24 : height / 2),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: side,
                  vertical: (height - 48) / 2,
                ),
                child: Opacity(
                  opacity: 1 - .32 * math.sin(math.pi * progress),
                  child: Wrap(
                    textDirection: TextDirection.ltr,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget recoveryNote(
    String id,
    Iterable<(String, String)> values, {
    Json? unfinished,
  }) => note(
    '${live(id)?.name ?? "Design"} · ${unfinished != null
        ? "Unfinished Value"
        : live(id) == null
        ? "Earlier Draft"
        : "Earlier Draft"}',
    actions: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (name, value) in values) ...[
          Text(
            '$name · ${display(value)}',
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
          ),
          CopyControl(value, label: 'Copy Value'),
        ],
        Wrap(
          children: [
            dangerButton(
              unfinished == null ? 'Discard These Edits' : 'Discard Value',
              saving ? null : () => discardGroup(id, unfinished: unfinished),
            ),
          ],
        ),
      ],
    ),
  );
  void showDetached() {
    if (saving || (detached.isEmpty && recoveryIds.isEmpty)) return;
    if (!settle()) parkEdit();
    _show(_View.recovery);
  }

  Widget detachedValues() => Column(
    children: [
      top('Recover Values', widget.name),
      Expanded(
        child: ListView(
          children: [
            if (error != null) note(error!, bad: true),
            if (stale)
              note(
                'The database changed. Your drafts are still here. Start a new chat to edit a current table.',
              ),
            for (final item in detached)
              recoveryNote(
                item['table'] ?? 'Unfinished Field',
                recoverableFields(item['editing']),
                unfinished: item,
              ),
            for (final id in recoveryIds)
              recoveryNote(id, [
                for (final op in edits(id)) ...recoverableFields(op),
                if (blank?['id'] == id) ...recoverableFields(blank!),
              ]),
          ],
        ),
      ),
    ],
  );
}

class _Dots extends CustomPainter {
  _Dots(this.camera, this.color) : super(repaint: camera);
  final TransformationController camera;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()
      ..color = Color.lerp(color, Colors.grey, .23)!
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    final points = <Offset>[];
    final spacing = (17 * camera.value.getMaxScaleOnAxis()).clamp(12.0, 32.0);
    for (
      double x = camera.value.storage[12] % spacing;
      x < size.width;
      x += spacing
    ) {
      for (
        double y = camera.value.storage[13] % spacing;
        y < size.height;
        y += spacing
      ) {
        points.add(Offset(x, y));
      }
    }
    canvas.drawPoints(PointMode.points, points, dot);
  }

  @override
  bool shouldRepaint(_Dots old) => old.color != color || old.camera != camera;
}
