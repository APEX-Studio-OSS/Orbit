import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PointMode;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart'
    show kPrimaryButton, kTouchSlop, GestureBinding, PointerSignalEvent;
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;

import '../../domain/design.dart';
import '../../domain/edit_session.dart';
import '../../domain/models.dart';
import '../../domain/table_blueprint.dart';
import '../../ui/action_surfaces.dart';
import '../../ui/controls.dart';
import '../../ui/grid_geometry.dart';
import '../../ui/orbit_controls.dart';
import '../../ui/orbit_icons.dart';
import 'draft_history.dart';
import 'inline_cell.dart';
import 'relationship_layer.dart';
import 'sheet_viewport.dart';
import 'table_controls.dart';
import '../../engine/execution.dart' show digest;

part 'canvas.dart';
part 'movement.dart';
part 'cards.dart';
part 'editor.dart';
part 'rows.dart';
part 'grid.dart';
part 'links.dart';
part 'connections.dart';
part 'link_editor.dart';
part 'save.dart';
part 'feedback.dart';
part 'columns.dart';
part 'keys.dart';
part 'cell_editor.dart';
part 'sheet_controls.dart';

class Designer extends StatefulWidget {
  const Designer({
    super.key,
    required this.pid,
    required this.chat,
    required this.name,
    required this.schema,
    required this.revision,
    required this.tables,
    required this.refreshDock,
    required this.saved,
    required this.session,
    required this.history,
    required this.returnToSql,
    required this.unsaved,
    this.writing = false,
    required this.remember,
    this.forget,
    required this.ask,
    required this.flush,

    required this.stop,
    required this.confirm,
    required this.commit,
    required this.onFocused,
    required this.reload,
    required this.onDraft,
  });
  final String pid, chat, name, schema;
  final int revision, session;
  final VoidCallback refreshDock;

  final List<Relation> tables;
  final Json saved;
  final DraftHistory<String>? Function(String?) history;
  final void Function(String?, DraftHistory<String>) remember;
  final ValueChanged<String>? forget;
  final VoidCallback returnToSql;
  final bool unsaved, writing;
  final Future<dynamic> Function(String, Json) ask;
  final Future<bool> Function() flush;
  final Future<String?> Function(Json, String, String) commit;
  final ValueChanged<bool> onFocused;
  final Future<void> Function() reload;
  final Future<bool> Function(String, String, String) confirm;

  final VoidCallback stop;
  final void Function(Json?, Json, Json) onDraft;
  @override
  State<Designer> createState() => DesignerState();
}

enum _View { map, table, key, recovery, compare }

class DesignerState extends State<Designer> with TickerProviderStateMixin {
  final input = TextEditingController();
  final node = FocusNode();
  final camera = TransformationController();
  late final AnimationController motion;
  Matrix4? start, end;
  late final sessionState = EditSession((
    chat: widget.chat,
    database: widget.pid,
    revision: widget.revision,
    schema: widget.schema,
  ), generation: widget.session);
  DraftHistory<String> get track => sessionState.history;
  set track(DraftHistory<String> h) => sessionState.history = h;
  Json get base => sessionState.base;
  set base(Json v) => sessionState.base = v;
  late Json positions;
  Json get undo => sessionState.undo;
  List<Json> get ops => sessionState.operations;
  set ops(List<Json> v) => sessionState.operations = v;
  String? get selected => sessionState.table;
  set selected(String? v) => sessionState.table = v;
  Json? get editing => sessionState.editing;
  // Only the transient field is local. Staging a valid definition moves it
  // into the owning table's persistent undo history in a single step.
  final _columnPast = <Json>[], _columnFuture = <Json>[];
  bool columnFolded = false;
  set editing(Json? v) {
    _columnPast.clear();
    _columnFuture.clear();
    columnFolded = false;
    sessionState.editing = v;
    if (v?['mode'] == 'column' &&
        v?['new'] != true &&
        !stale &&
        selected != null &&
        ids.contains(selected)) {
      final Json value = v!['value'];
      final baseField = fields(
        selected!,
      ).where((item) => item['id'] == value['id']).firstOrNull;
      if (baseField != null && jsonEncode(baseField) != jsonEncode(value)) {
        _columnPast.add(duplicate(baseField));
      }
    }
  }

  Json? get blank => sessionState.blank;
  set blank(Json? v) => sessionState.blank = v;
  int get generation => sessionState.generation;
  final pages = <String, int>{}, scroll = <String, List<double>>{};
  final data = <String, List<Json>>{};
  final pageOffsets = <(String, int), double>{};
  final pending = <String>{};
  final loadErrors = <String, String>{};
  final sheet = GlobalKey<SheetViewportState>();
  String? revealing;
  bool submitted = false;
  String? deletionIssue;
  String? checkedRow, checkedField;
  EditRejected? rejection;
  // An unfinished editor is never part of a database mutation.
  ({String table, Json edit, String after, bool staged})? removedEditor;
  bool restoredEditor = false;
  int historyStep = 0;
  final _names = <String, TextEditingController>{};
  int keyCheck = 0;
  bool checkingKey = false;
  final typeAnchor = GlobalKey();
  final editorViewport = GlobalKey();
  bool checkingOverlay = false;
  bool pickingType = false;
  String? protectedAction;
  String? protectedReason;
  TextEditingController nameController(String id, String name) {
    final ctl = _names.putIfAbsent(
      id,
      () => TextEditingController.fromValue(editValue(name)),
    );
    if (ctl.text != name) {
      ctl.value = editValue(name, caret: ctl.selection.extentOffset);
    }
    return ctl;
  }

  String nameKey(Json edit) => edit['mode'] == 'rename'
      ? 'title:$selected'
      : 'field:$selected:${edit["value"]["id"]}';

  void restoreName(Json edit) {
    final String text = edit['value']['name'];
    final value = editValue(text, caret: edit['caret']);
    _formName.value = value;
    nameController(nameKey(edit), text).value = value;
  }

  final expanded = <String>{};
  final _builderScroll = ScrollController();
  final _rowScroll = ScrollController();
  Size? _editorSize;
  int? inspectedIndex;
  bool columns = false, linking = false;
  String? activeRecord, linkTable;
  final anchors = <Object, GlobalKey>{};
  final sections = <String, bool>{};
  final sectionOffsets = <(String, bool), double>{};
  final _titleFocus = FocusNode();
  final _builderFocus = <String, FocusNode>{};
  final _formName = TextEditingController();

  int choicePage = 0, request = 0;
  bool saving = false, starting = false, fromComposer = false;
  // The model receives complete steps immediately. Only the card and
  // its routes listen to the short interpolation between accepted positions.
  late final AnimationController travelClock;
  Offset? travelOrigin;
  String? travelling;
  int movementSession = 0;
  int? movePointer;
  VoidCallback? cancelHold;
  String? _moving;
  String? get moving => _moving;
  set moving(String? value) {
    if (value == _moving) return;
    cancelHold?.call();
    movementSession++;
    _moving = value;
  }

  void finishMoving() {
    if (moving == null) return;
    repaint(() => moving = null);
    publish();
  }

  String? error, editingName, example, exampleError;
  bool inspecting = false;
  String? linkPicker;
  ({String table, String? previous})? canvasReturn;
  final connectionOrigins = <_EditorOrigin>[];
  final detached = <Json>[];
  List<String> get recoveryIds => {
    ...missing,
    if (stale) ...[
      ...ops.map(ownerOf),
      ...undo.keys,
      if (blank != null) blank!['id'] as String,
    ],
  }.toList();
  List<String> get missing =>
      ops.map(ownerOf).where((id) => !ids.contains(id)).toSet().toList();
  List<Json>? candidates, choices;
  _View _view = _View.map;
  bool _returning = false;
  Timer? timer;
  Size viewport = Size.zero;
  Offset viewportOrigin = Offset.zero;
  bool hasCamera = false, fitQueued = false;
  double width = 296, fieldHeight = 58, headerHeight = 49;
  String? routeKey;
  List<_RouteLine> _lines = [];
  double get zoom => camera.value.getMaxScaleOnAxis();
  bool get stale => sessionState.stale;
  List<Json> get creations => [
    if (!stale) ...ops.where((o) => o['kind'] == 'create'),
    if (!stale && blank != null) blank!,
  ];
  List<String> get ids => [
    for (final t in widget.tables) t.name,
    for (final c in creations) c['id'],
  ];
  Relation? live(String? id) =>
      widget.tables.where((t) => t.name == id).firstOrNull;
  Json? creation(String? id) =>
      creations.where((c) => c['id'] == id).firstOrNull;
  List<Json> edits(String? id) => ops.where((o) => ownerOf(o) == id).toList();
  List<Json> get current => stale ? [] : edits(selected);
  List<Json> get staged => sessionState.staged;
  bool get structure => current.any((o) => !isRowOp(o));
  bool get hasRows => current.any(isRowOp);
  String title(String id) {
    final c = creation(id);
    if (c != null) {
      return c['table'].toString().trim().isEmpty
          ? 'Untitled Table'
          : c['table'];
    }
    if (stale) return id;
    return edits(id)
            .where((o) => o['kind'] == 'rename' && o['field'] == null)
            .firstOrNull?['name'] ??
        id;
  }

  List<Json> fields(String id) {
    final c = creation(id);
    return c == null
        ? projectedFields(live(id)!, stale ? [] : edits(id))
        : columnsOf(c);
  }

  Json get identity => {'schema': widget.schema, 'revision': widget.revision};
  Json fresh() => {
    ...identity,
    'pid': widget.pid,
    'chat': widget.chat,
    'token': uid(),
    'done': 0,
  };
  Json? get draft => sessionState.draft;
  String snapshot() => sessionState.snapshot();
  void bindHistory() {
    final previous = widget.history(selected);
    track =
        previous != null &&
            previous.ticket.context.chatId == widget.chat &&
            previous.ticket.context.databaseId == widget.pid &&
            previous.ticket.context.databaseRevision == widget.revision &&
            previous.ticket.context.schemaDigest == widget.schema &&
            previous.value == snapshot()
        ? previous
        : history();
    final Json? stored = undo[selected];
    if (previous != track &&
        stored != null &&
        stored['snapshot'] == digest(snapshot())) {
      track.decodeHistory(stored);
    }
    // Older restored drafts may have no retained history. A standalone
    // drop has exactly one safe predecessor, the unchanged saved table.
    if (deleting &&
        current.length == 1 &&
        !track.canUndo &&
        selected != null &&
        live(selected) != null &&
        track.value == snapshot()) {
      track.restore([
        jsonEncode({'ops': <Json>[], 'blank': null}),
      ], track.future.toList());
    }
    track.invalidatePreview();
    widget.remember(selected, track);
  }

  void repaint([VoidCallback? change]) {
    if (!mounted) return;
    final prior = moving;
    setState(change ?? () {});
    if (moving != prior) widget.refreshDock();
  }

  void later(VoidCallback action) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) action();
      });
  void message(String text) => repaint(() {
    error = text;
    checkedRow = cellActive ? editing!['rid'] : null;
    checkedField = cellActive ? editing!['col'] : null;
  });
  DraftHistory<String> history() => DraftHistory(
    (
      databaseId: widget.pid,
      chatId: widget.chat,
      draftId: uid(),
      schemaDigest: widget.schema,
      databaseRevision: widget.revision,
      generation: widget.session,
    ),
    snapshot(),
    capacity: 32,
  );

  @override
  void initState() {
    super.initState();
    // A first-frame exit may precede the first camera animation. Creating
    // a ticker during dispose would consult an already detached TickerMode.
    travelClock =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 96),
          value: 1,
        )..addListener(() {
          routeKey = null;
        });
    motion = AnimationController(vsync: this)..addListener(_animate);
    final Json? saved = widget.saved['canvases']?[widget.pid];
    base = saved == null ? fresh() : duplicate(saved);
    ops = operations(base);
    base.remove('ops');
    positions = duplicate(widget.saved['positions'] ?? <String, dynamic>{});
    final Json session = duplicate(
      widget.saved['sessions']?[widget.pid] ?? <String, dynamic>{},
    );
    undo.addAll(Json.from(session['undo'] ?? {}));
    blank = session['blank'];
    selected = session['table'] ?? widget.saved['focused'];
    // Earlier blank forms saved an active column without a table field.
    if (session['table'] == null &&
        blank != null &&
        session['editing'] != null) {
      selected = blank!['id'];
      session['table'] = selected;
    }
    fromComposer = session['fromComposer'] == true;
    if (saved == null &&
        session['origin'] != null &&
        (undo.isNotEmpty || blank != null)) {
      base = duplicate(session['origin']);
    }
    if (session['recoveryOnly'] == true) base['recoveryOnly'] = true;
    final retained = session['detached'];
    if (retained is Map) detached.add(Json.from(retained));
    if (retained is List) detached.addAll(entriesOf(retained));
    final Json? active = session['editing'];
    if (!ids.contains(selected) ||
        stale ||
        active != null &&
            (active['revision'] != widget.revision ||
                active['schema'] != widget.schema)) {
      if (active != null) detached.add({'table': selected, 'editing': active});

      session.remove('editing');
      selected = null;
    }
    if (session['table'] == selected && selected != null) _view = _View.table;
    columns = creation(selected) != null || session['columns'] == true;
    editing = session['editing'];
    if (editing != null && _view == _View.table) {
      final mode = editing!['mode'];
      if (mode == 'column' || mode == 'rename') {
        columns = true;
        restoreName(editing!);
      } else if (mode == 'cell') {
        if (editing!['insert'] == true &&
            !ops.any((o) => o['id'] == editing!['rid'])) {
          ops.add({
            'id': editing!['rid'],
            'kind': 'insert',
            'table': selected,
            'patch': <String, dynamic>{},
          });
        }
        activeRecord = editing!['rid'];
        input.value = editValue(editing!['text'], caret: editing!['caret']);
      } else {
        editing = null;
      }
    } else {
      editing = null;
    }
    for (final t in widget.tables) {
      final int i =
          (t.name == selected && cellActive ? editing!['page'] : null) ??
          widget.saved['pages']?[t.name] ??
          0;
      pages[t.name] = i.clamp(0, math.max(0, (t.count - 1) ~/ pageSize));
      final List? s = widget.saved['sheetScroll']?[t.name];
      if (s != null) scroll[t.name] = [for (final v in s) v.toDouble()];
    }
    final List? v = widget.saved['view'];
    hasCamera = v != null;
    if (v != null) {
      camera.value = _matrix(v[0].toDouble(), v[1].toDouble(), v[2].toDouble());
    }
    bindHistory();
    later(() {
      _place();
      widget.onFocused(_view != _View.map);
      widget.refreshDock();

      if (_view != _View.map && live(selected) != null) loadRows(selected!);
      if (columnActive) requestExample();
      if (cellActive && editing!['picker'] == true) {
        final stored = live(selected);
        final key = stored == null
            ? null
            : editableTable(
                stored,
              ).fields.where((c) => c.name == editing!['col']).firstOrNull;
        if (key != null) loadChoices(key, 0);
      }
      repaint();
    });
  }

  @override
  void dispose() {
    sessionState.close();
    timer?.cancel();
    track.invalidatePreview();
    node.dispose();
    input.dispose();
    cancelHold?.call();
    travelClock.dispose();
    motion.dispose();
    camera.dispose();
    _builderScroll.dispose();
    _rowScroll.dispose();
    _formName.dispose();

    _titleFocus.dispose();
    for (final c in _names.values) {
      c.dispose();
    }

    for (final focus in _builderFocus.values) {
      focus.dispose();
    }
    super.dispose();
  }

  void defer() {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 100), publish);
  }

  void publish({Matrix4? cameraTarget}) {
    timer?.cancel();
    final transform =
        cameraTarget ?? (motion.isAnimating ? end : null) ?? camera.value;
    if (!mounted) return;
    final change = draft;
    final include = hasFieldChange;
    // Typing is a single undo step even if the app closes before focus moves.
    final stacks = Json.from(undo);
    if (editingName != null && selected != null && snapshot() != track.value) {
      final local =
          DraftHistory<String>(
              track.ticket.context,
              track.value,
              capacity: track.capacity,
            )
            ..restore(track.past, track.future)
            ..change(snapshot());
      stacks[selected!] = {
        'snapshot': digest(local.value),
        ...local.encodeHistory(),
      };
    }
    final session = <String, dynamic>{
      if (stacks.isNotEmpty) 'undo': stacks,
      if (columns && _view == _View.table) 'columns': true,
      if (_view != _View.map &&
          _view != _View.recovery &&
          (selected != blank?['id'] || stacks.containsKey(selected) || include))
        'table': selected,
      if (detached.isNotEmpty) 'detached': detached,
      if (stacks.isNotEmpty || blank != null) 'origin': base,
      if (blank != null &&
          (include ||
              stacks.containsKey(blank!['id']) ||
              detached.any((entry) => entry['table'] == blank!['id'])))
        'blank': blank,
      if (fromComposer && _view != _View.map) 'fromComposer': true,
      if (include)
        'editing': {
          ...editing!,
          if (editing!['mode'] == 'cell') ...{
            'caret': input.selection.extentOffset,
            'anchor': input.selection.baseOffset,
          } else if (renaming || columnActive)
            'caret': _names[nameKey(editing!)]?.selection.extentOffset,
        },
    };
    widget.onDraft(
      change == null ? null : duplicate(change),
      duplicate({
        'positions': {
          for (final e in positions.entries)
            if (e.key != blank?['id']) e.key: e.value,
        },
        'focused': selected,
        if (hasCamera)
          'view': [
            transform.storage[12],
            transform.storage[13],
            transform.getMaxScaleOnAxis(),
          ],
        'sheetScroll': scroll,
        'pages': pages,
      }),
      duplicate(session),
    );
  }

  void invalidate() {
    clearFeedback();
    sessionState.invalidate();
    track.invalidatePreview();

    error = null;
  }

  void resumeTable(String? id) {
    if (_view == _View.table && id == selected) return;
    if (id == null || !ids.contains(id) || stale) {
      recoverDetached();
      return;
    }
    if (!settle()) parkEdit();
    open(id);
  }

  void recoverDetached() => showDetached();
  Widget dockActions(double progress) => mapActions(progress);
  bool get movingCard => moving != null;
  void startTable() {
    if (_view == _View.map && moving == null) createTable();
  }

  void suspend() {
    if (moving != null) repaint(() => moving = null);
    finish();
    invalidate();
    publish();
    repaint();
  }

  void keepUndo() {
    if (selected == null) return;
    if (!track.canUndo && !track.canRedo) {
      undo.remove(selected);
      return;
    }
    undo[selected!] = {
      'snapshot': digest(track.value),
      ...track.encodeHistory(),
    };
  }

  void capture() {
    _place();
    final value = snapshot();
    if (value != track.value) {
      track.change(value);
      keepUndo();
      base['token'] = uid();
      invalidate();
    }
    routeKey = null;
    publish();
    repaint();
  }

  void finish() {
    cancelHold?.call();
    if (editingName != null) finishName();
  }

  Set<String> visibleEditorIds() {
    if (selected == null || !ids.contains(selected)) return {};
    if (columns || creation(selected) != null) {
      return {for (final field in projected) field['id'] as String};
    }
    return {
      for (final row in rowsOf(live(selected)!))
        if (overlay(row)?['kind'] != 'delete') row['rid'] as String,
    };
  }

  void travel(bool redo) {
    if (checkingKey || saving || stale) return;
    historyStep++;
    if (travelRemoval(redo)) return;
    restoredEditor = false;
    if (columnActive && travelColumn(redo)) return;
    final visible = visibleEditorIds();
    if ((cellActive || renaming) && !settle()) {
      focusProblem();
      return;
    }
    finish();
    if (columnActive) {
      final f = workingColumn!;
      final original = fields(
        selected!,
      ).where((c) => c['id'] == f['id']).firstOrNull;
      // A restored, unfinished column may have no in-memory history yet.
      if (original == null || jsonEncode(f) != jsonEncode(original)) {
        if (!settle()) {
          focusProblem();
          return;
        }
        if (redo) return;
      }
    }
    if (redo) {
      track.redo();
    } else {
      track.undo();
    }
    keepUndo();
    final Json state = jsonDecode(track.value);
    final index = ops.indexWhere((o) => ownerOf(o) == selected);
    ops.removeWhere((o) => ownerOf(o) == selected);
    ops.insertAll(index < 0 ? ops.length : index, operations(state));
    if (blank?['id'] == selected || state['blank'] != null) {
      blank = state['blank'];
    }
    editing = null;
    checkingKey = false;
    keyCheck++;
    linking = false;
    exampleError = null;
    request++;
    routeKey = null;
    revealing = visibleEditorIds().difference(visible).firstOrNull;
    if (!ids.contains(selected)) {
      widget.onFocused(false);
      _view = _View.map;
      selected = null;
    }
    base['token'] = uid();
    invalidate();
    publish();
    repaint();
  }

  void _show(_View next) {
    finish();
    FocusManager.instance.primaryFocus?.unfocus();
    sessionState.invalidate();
    request++;
    track.invalidatePreview();
    widget.onFocused(next != _View.map);
    error = null;
    _returning =
        next == _View.map || (next == _View.table && _view != _View.map);
    submitted = false;
    clearFeedback();
    _view = next;
    if (next == _View.map) {
      moving = null;
      _place();
    }
    publish();
    repaint();
  }

  bool back() {
    if (saving) return true;
    checkingKey = false;
    keyCheck++;

    if (moving != null) {
      finishMoving();
      return true;
    }
    if (_view == _View.map) return false;
    if (_view == _View.compare) {
      _show(_View.table);
      return true;
    }
    if (_view == _View.table) {
      if (linking) {
        repaint(() => linking = false);
        return true;
      }
      if (cellActive && editing!['picker'] == true) {
        cancelEditing();
        return true;
      }
      if (!settle()) parkEdit();
      rememberOffset();
    }
    if (_view == _View.table || _view == _View.recovery) {
      finish();
      editing = null;
      if (_view == _View.table &&
          blank != null &&
          selected == blank!['id'] &&
          !undo.containsKey(selected) &&
          !detached.any((entry) => entry['table'] == selected)) {
        positions.remove(selected);
        blank = null;
        selected = null;
      }
      if (_view == _View.table && connectionOrigins.isNotEmpty) {
        returnToConnection();
        return true;
      }
      final origin = canvasReturn;
      canvasReturn = null;
      if (origin != null && origin.table == selected) {
        selected = ids.contains(origin.previous) ? origin.previous : null;
        bindHistory();
        routeKey = null;
      }
      final sql = fromComposer && _view == _View.table;
      fromComposer = false;
      _show(_View.map);
      if (sql) widget.returnToSql();
      return true;
    }
    editing = null;
    _show(_View.table);
    return true;
  }

  void open(String id, {bool connection = false, String? linkField}) {
    if (!ids.contains(id) || saving) return;
    if (_view == _View.map) {
      connectionOrigins.clear();
      canvasReturn = connection ? (table: id, previous: selected) : null;
    }
    // A new table session must not revive an old selection range. Within
    // a live session the platform keeps full control of the selection.
    for (final entry in _names.entries) {
      if (entry.key == 'title:$id' || entry.key.startsWith('field:$id:')) {
        final controller = entry.value;
        if (!controller.selection.isCollapsed) {
          controller.value = editValue(
            controller.text,
            caret: controller.selection.extentOffset,
          );
        }
      }
    }
    finish();
    motion.stop();
    editing = null;
    selected = id;
    removedEditor = null;
    restoredEditor = false;
    linking = false;
    activeRecord = null;
    columns = creation(id) != null || sections[id] == true;
    moving = null;
    bindHistory();
    _show(_View.table);
    recoverField(id, linkField: linkField);
    restoreOffset();
    if (live(id) != null) loadRows(id);
    if (!connection && creation(id) != null && creation(id)!['table'] == '') {
      later(() {
        if (_view == _View.table && selected == id) _titleFocus.requestFocus();
      });
    }
  }

  void createTable() {
    if (stale) {
      _show(_View.recovery);
      return;
    }
    if (saving ||
        starting ||
        !mounted ||
        base['pid'] != widget.pid ||
        base['chat'] != widget.chat) {
      return;
    }
    if (!settle()) parkEdit();
    starting = true;
    fromComposer = false;
    finish();
    if (blank != null && undo.containsKey(blank!['id'])) {
      final held = blank!;
      // A blank, reversible form is still reachable by its stable identity.
      if (blankTable(held)) {
        open(held['id']);
        starting = false;
        return;
      }
    }
    blank ??= newTable();
    final id = blank!['id'];
    _place();

    open(id);
    later(() {
      starting = false;
      if (_view == _View.table && selected == id) _titleFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final child = switch (_view) {
      _View.map => mapView(),
      _View.recovery => detachedValues(),
      _View.key => keyPage(),
      _View.compare => comparison(live(selected!)!),
      _View.table => tableEditor(),
    };
    return AbsorbPointer(
      absorbing: saving,
      child: AnimatedSwitcher(
        // Drop the previous editor immediately. An exit animation may not
        // retain the same focus node, form controller or grid GlobalKey.
        layoutBuilder: (current, _) => SizedBox.expand(child: current),
        duration: OrbitMotion.slide(context),
        switchInCurve: OrbitMotion.ease,
        switchOutCurve: OrbitMotion.ease,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation.drive(Tween<double>(begin: .22, end: 1)),
          child: SlideTransition(
            position: Tween(
              begin: Offset(_returning ? -.085 : .085, 0),
              end: Offset.zero,
            ).animate(animation),
            textDirection: Directionality.of(context),
            child: child,
          ),
        ),
        child: KeyedSubtree(key: ValueKey(_view), child: child),
      ),
    );
  }
}
