import 'dart:async';
import 'dart:ui' as ui;
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        BoxParentData,
        ContainerBoxParentData,
        ContainerRenderObjectMixin,
        RenderBox,
        RenderBoxContainerDefaultsMixin;
import '../domain/models.dart';
import '../domain/edit_session.dart' show EditRejected, EditUncertain;
import '../data/catalog.dart' show WorkspaceStorage;
import '../domain/direct_actions.dart';
import '../domain/composer.dart';
import '../ui/panels.dart';
import '../features/databases/directory.dart';
import '../features/chats/drawer.dart';
import '../features/chats/drawer_tools.dart';
import '../features/progress/activity.dart';
import '../features/progress/identity.dart';
import '../features/progress/portrait.dart';
import '../features/settings/settings.dart';
import '../ui/settings_page.dart';
import '../domain/design.dart';
import '../engine/execution.dart' show digest;
import '../features/designer/design.dart';
import '../features/designer/sheet_viewport.dart';
import '../ui/grid_geometry.dart';
import '../features/designer/draft_history.dart';
import '../ui/orbit_controls.dart';
import '../ui/orbit_icons.dart';
import '../engine/worker.dart';
import '../ui/action_surfaces.dart';
import '../ui/controls.dart';

import '../domain/commands.dart';
import '../domain/error_help.dart';
import '../features/progress/avatar.dart';

part '../features/workspace/thread.dart';
part '../features/designer/bridge.dart';
part '../features/databases/projects.dart';
part '../features/chats/navigation.dart';
part '../features/workspace/empty_workspace.dart';
part '../features/workspace/submission.dart';
part 'routes.dart';
part '../features/workspace/chrome.dart';
part 'orphan_recovery.dart';
part '../features/progress/settings_navigation.dart';
part '../features/chats/actions.dart';

const documents = MethodChannel('com.orbit.apex/documents');

class Workspace extends StatefulWidget {
  final Repository repo;

  final bool tile;
  const Workspace(this.repo, {super.key, this.tile = false});
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final modeClock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final modeProgress = modeClock.drive(
    CurveTween(curve: Curves.easeInOutCubic),
  );
  String? keyboardChat;
  int? pendingSqlFocus;

  void focusComposer() {
    if (!mounted || design || !foreground) return;
    pendingSqlFocus = modeRequest;
    if (modeClock.isDismissed) finishSqlFocus(AnimationStatus.dismissed);
  }

  void finishSqlFocus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || pendingSqlFocus == null) return;
    final ticket = pendingSqlFocus;
    pendingSqlFocus = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ticket == modeRequest &&
          !design &&
          available &&
          foreground &&
          !loading &&
          !switching &&
          focus.canRequestFocus &&
          ModalRoute.isCurrentOf(context) == true &&
          !(scaffold.currentState?.isDrawerOpen ?? false)) {
        focus.requestFocus();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void requestTileKeyboard() {
    keyboardChat = chat;
    WidgetsBinding.instance.addPostFrameCallback((_) => showTileKeyboard());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void tileFocusChanged() {
    if (focus.hasPrimaryFocus && keyboardChat == chat) requestTileKeyboard();
  }

  void showTileKeyboard() {
    if (!mounted || keyboardChat == null || !foreground || loading) return;
    if (keyboardChat != chat ||
        design ||
        !available ||
        editor.text.isNotEmpty ||
        ModalRoute.of(context)?.isCurrent != true) {
      keyboardChat = null;
      return;
    }
    if (focus.context == null) return;
    focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          keyboardChat != chat ||
          !foreground ||
          design ||
          !focus.hasPrimaryFocus ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      keyboardChat = null;
      SystemChannels.textInput
          .invokeMethod<void>('TextInput.show')
          .catchError((Object _) {});
      documents
          .invokeMethod<void>('showTileKeyboard')
          .catchError((Object _) {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  String chat = uid();
  // A failed reload must retry the resolved owner, never the erased chat.
  ({String owner, String text})? copyReload;
  final historyChanges = ValueNotifier<int>(0);
  bool editingChat = false, tileWaiting = false;
  final actions = OrbitDirectActions();
  String? latestResult;
  bool focusedDesign = false;

  final openPages = <String>{};
  late final buildInfo = documents.invokeMapMethod<String, dynamic>(
    'buildInfo',
  );
  bool foreground = true, identitySaving = false;
  String get name => project['name'] ?? '';
  bool get available => pid.isNotEmpty && diagnostic == null;
  String get draftTarget => state['draftTarget'] ?? pid;

  bool panelVisible = true;

  final drawerTools = GlobalKey<OrbitDrawerToolsState>();
  final scaffold = GlobalKey<ScaffoldState>();
  final editor = TextEditingController();
  final focus = FocusNode();
  final feed = ScrollController();
  var canvasKey = GlobalKey<DesignerState>();
  final designHistories = <String, DraftHistory<String>>{};
  String schemaDigest = '';
  bool changingMode = false;
  bool canvasMounted = false;
  int modeRequest = 0;
  int canvasSession = 0;
  List<Relation> tables = [];
  List<Attempt> history = [];
  List<Json> projects = [];
  List<Json> retained = [];
  Json directoryCache = {};
  int databaseDirection = 0;
  bool selectingDatabase = false;
  int directoryRequest = 0;
  Json project = {}, prefs = {}, state = {};
  String get pid => project['id'] ?? '';
  bool get design => state['design'] == true;

  bool cancelled = false;
  bool busy = false,
      loading = true,
      restoring = false,
      applying = false,
      pinned = true;
  String? diagnostic, loadError;
  int epoch = 0, revision = 0, generation = 0, historyRequest = 0;
  bool switching = false, paging = false, saveFailed = false;
  String? cursorTerm;
  int cursorOffset = 0;
  Json? chatCursor;
  Timer? debounce;
  Future<bool> writing = Future.value(true);
  final drafts = <String, Json>{};
  Future<dynamic> ask(String op, [Json args = const {}]) =>
      widget.repo.call(op, pid, {...args, '_chat': chat});

  @override
  void initState() {
    super.initState();
    documents.setMethodCallHandler((call) async {
      if (call.method == 'newChat') {
        tileWaiting = true;
        await handleTile();
      }
    });
    WidgetsBinding.instance.addObserver(this);
    modeClock.addStatusListener(finishSqlFocus);
    focus.addListener(tileFocusChanged);
    editor.addListener(edited);
    feed.addListener(scrolled);
    load().then((_) {
      if (mounted &&
          widget.tile &&
          available &&
          !design &&
          editor.text.isEmpty) {
        requestTileKeyboard();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = still(context);
    final visible = TickerMode.valuesOf(context).enabled;
    if ((reduced || !visible) && modeClock.isAnimating) {
      modeClock.value = design ? 1 : 0;
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.repo.stop();
    modeClock.dispose();
    focus.dispose();
    historyChanges.dispose();
    editor.dispose();
    feed.dispose();
    documents.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState next) {
    foreground = next == AppLifecycleState.resumed;
    if (foreground && keyboardChat == chat) requestTileKeyboard();
    if (!foreground) pendingSqlFocus = null;
    if (editingChat) return;
    if (!foreground) {
      canvasSession++;
      canvasKey.currentState?.suspend();
      cancelled = true;
      epoch++;
      widget.repo.stop();
      save();
    } else {
      // Suspension invalidates the canvas session. Refresh the Designer before
      // the next grip builds its dock, even when motion is disabled and no
      // animation frame would otherwise refresh the parent.
      if (design) redraw(() {});
      handleTile();
    }
  }

  void edited() {
    if (loading || restoring || editingChat || applying) return;
    if (editor.text != state['draft']) {
      epoch++;
      redraw(() {});
      state.remove("delivery");
      state.remove("deliveryScope");
      if (editor.text.isEmpty || (state['draft'] ?? '') == '') {
        final changedTarget = draftTarget != pid;
        state['draftTarget'] = pid;
        state['draftName'] = name;
        if (changedTarget) redraw(() {});
      }
    }
    state['draft'] = editor.text;
    state['start'] = editor.selection.baseOffset;
    state['end'] = editor.selection.extentOffset;
    schedule();
  }

  void scrolled() {
    if (loading || switching || restoring || editingChat || design) return;
    if (feed.hasClients) state['scroll'] = feed.offset;
    schedule();
  }

  void schedule() {
    if (editingChat || loading || copyReload != null || !mounted) return;
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 150), save);
  }

  Future<bool> save() {
    debounce?.cancel();
    if (copyReload != null) return Future.value(false);
    if (editingChat || loading || applying) return Future.value(true);
    final key = chat;
    final target = pid;
    final value = duplicate(state);
    drafts[key] = value;
    return writing = writing.then((_) async {
      bool current() => identical(drafts[key], value);
      try {
        await widget.repo.call('state', target, {...value, '_chat': key});
        if (current()) {
          drafts.remove(key);
          if (mounted) historyChanges.value++;
          if (chat == key &&
              saveFailed &&
              jsonEncode(value) == jsonEncode(state)) {
            redraw(() {
              saveFailed = false;
              if (workspaceRetry == flush) workspaceIssue = null;
            });
          }
        }
        return true;
      } catch (_) {
        if (current() && chat == key && !saveFailed) {
          redraw(() => saveFailed = true);
          if (mounted) {
            notice('Draft unsaved. Retry before leaving Orbit.', retry: flush);
          }
        }
        return false;
      }
    });
  }

  Future<bool> flush() async {
    canvasKey.currentState?.finish();
    canvasKey.currentState?.publish();
    final key = chat;
    while (mounted && key == chat) {
      final snapshot = jsonEncode(state);
      if (!await save() || !mounted || chat != key) return false;
      if (snapshot == jsonEncode(state) && !drafts.containsKey(key)) {
        return true;
      }
    }
    return false;
  }

  Future<bool> prepareSwitch() async {
    if (busy ||
        applying ||
        switching ||
        editingChat ||
        loading ||
        changingMode) {
      notice('Finish the current operation first.');
      return false;
    }
    return flush();
  }

  Future<void> earlier() async {
    if (paging || loading || switching) return;
    final token = historyRequest, origin = generation, start = history.length;
    paging = true;
    try {
      final List<Attempt> more = await ask('history', {'offset': start});
      if (!mounted ||
          origin != generation ||
          token != historyRequest ||
          start != history.length) {
        return;
      }
      if (more.isEmpty) {
        notice('No earlier queries.');
        return;
      }
      final ids = history.map((a) => a.id).toSet();
      redraw(() => history = [...history, ...more.where((a) => ids.add(a.id))]);
    } finally {
      if (origin == generation) paging = false;
    }
  }

  void keepSubmission(String text) {
    final held = List<String>.from(state['held'] ?? const []);
    if (held.contains(text)) return;
    redraw(() {
      state['held'] = [...held, text];
      state['heldTargets'] = {
        ...?state['heldTargets'] as Map?,
        text: [draftTarget, state['draftName'] ?? name],
      };
    });
    save();
  }

  // Keep SQL accessible even if a different database with the same name
  // was created after the original UUID disappeared.
  Iterable<Json> get unavailableSql sync* {
    for (final entry in (state['parkedSql'] as Map? ?? {}).entries) {
      final target = projects.where((p) => p['id'] == entry.key).firstOrNull;
      if (target != null && target['archived'] == 0 && target['bytes'] > 0) {
        continue;
      }
      yield <String, dynamic>{
        'name':
            target?['name'] ?? entry.value['draftName'] ?? 'Removed Database',
        'text': entry.value['draft'],
        'archived': target?['archived'] == 1,
      };
    }
  }

  bool get hasRecovery =>
      (state['held'] as List?)?.isNotEmpty == true || unavailableSql.isNotEmpty;

  Future<void> recoverySheet() async {
    final key = chat, original = pid, origin = generation;
    bool current() =>
        mounted && key == chat && original == pid && generation == origin;
    while (current() && hasRecovery) {
      final selected = await sheet<({String text, bool discard})>(
        'Unsaved Statements',
        (_) => stack([
          const Text(
            'Check history before running again. Nothing here runs automatically.',
          ),
          for (final draft in unavailableSql) ...[
            gap,
            Text(draft['name'], style: strong),
            Text(
              draft['archived']
                  ? 'Restore this database from Databases to resume editing.'
                  : 'The original database is unavailable. This copy stays read-only.',
            ),
            gap,
            CodeBlock(draft['text']),
            CopyControl(draft['text'], label: 'Copy SQL'),
          ],
          for (final text in List<String>.from(state['held'] ?? const [])) ...[
            gap,
            CodeBlock(text),
            Builder(
              builder: (c) => Wrap(
                children: [
                  CopyControl(text, label: 'Copy SQL'),
                  TextButton(
                    onPressed: () =>
                        closeOrbitSheet(c, (text: text, discard: false)),
                    child: const Text('Edit SQL'),
                  ).responsive(),
                  TextButton(
                    onPressed: () =>
                        closeOrbitSheet(c, (text: text, discard: true)),
                    child: Text(
                      'Discard',
                      style: TextStyle(color: destructiveInk(c)),
                    ),
                  ).responsive(),
                ],
              ),
            ),
          ],
        ]),
      );
      if (selected == null || !current() || !foreground) return;
      final text = selected.text;
      if (state['held']?.contains(text) != true) return;
      if (!selected.discard) {
        final target = state['heldTargets']?[text];
        offer(text, source: target?[0], sourceName: target?[1]);
        return;
      }
      final confirmed = await confirm(
        'Discard Copy?',
        'Your draft and history will stay.',
        'Discard',
        danger: true,
      );
      if (!current() || !foreground) return;
      if (confirmed && state['held']?.contains(text) == true) {
        redraw(() {
          state['held'] = List<String>.from(state['held'])..remove(text);
          state['heldTargets']?.remove(text);
        });
        await save();
      }
    }
  }

  void redraw(VoidCallback change) {
    if (mounted) setState(change);
  }

  String? workspaceIssue;
  VoidCallback? workspaceRetry;
  ({String attempt, String origin, String id, String name})? createdOffer;

  void notice(String message, {VoidCallback? retry}) {
    redraw(() {
      workspaceIssue = message;
      workspaceRetry = retry;
    });
  }

  Widget workspaceFeedback() => OrbitExpansion(
    child: workspaceIssue == null
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsetsDirectional.only(start: 10),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      workspaceIssue!,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
                if (workspaceRetry != null)
                  TextButton(
                    onPressed: workspaceRetry,
                    child: const Text('Retry'),
                  ).responsive(),
                action(
                  OrbitGlyph.close,
                  'Dismiss',
                  () => redraw(() => workspaceIssue = null),
                ),
              ],
            ),
          ),
  );

  Future<void> safe(Future<void> Function() job) async {
    try {
      await job();
    } catch (e) {
      notice(
        e is Problem
            ? e.message
            : e is PlatformException
            ? e.message ?? 'Document error'
            : 'Could not complete this action. Check the fields.',
      );
    }
  }

  Future<void> load([
    String? select,
    bool saved = false,
    String? nextChat,
    bool reopen = false,
    String? designReceipt,
  ]) async {
    if (switching || busy || editingChat || changingMode) {
      notice('Finish the current operation first.');
      return;
    }
    switching = true;
    epoch++;
    historyRequest++;
    paging = false;
    try {
      if (!saved && !loading && loadError == null && !await flush()) return;
      if (!mounted) return;
      final cleanup = copyReload;
      final owner = nextChat ?? chat;
      if (cleanup != null && owner != cleanup.owner) return;
      final keepMode = select != null && owner == chat ? design : null;
      final origin = generation;
      focus.unfocus();
      setState(() {
        // Keep the conversation mounted while its own write is reconciled.
        loading = generation == 0 || owner != chat || loadError != null;
        loadError = null;
      });
      // Return the selected project's schema and drafts from the very job
      // that activates it. Do not look up an ambient selection afterwards.
      final Json j = await widget.repo.call('home', pid, {
        '_chat': owner,
        'reopen': reopen,
        'select': ?select,
      });
      if (!mounted || generation != origin) return;
      if (select != null && j['project']['id'] != select) {
        throw const Problem('The database changed. Choose it again.');
      }
      // A reply without a terminal receipt cannot replace the live editor.
      // Its existing session will enter Check Result and retain the draft.
      if (designReceipt != null &&
          owner == chat &&
          design &&
          !(j['history'] as List<Attempt>).any(
            (row) => row.id == designReceipt,
          )) {
        return;
      }
      // Adopt metadata, immutable results, drafts and the row cache as a
      // single generation. A row-only change can leave the schema unchanged.
      final String destination = j['project']['id'] ?? '';
      final sameWorkspace = owner == chat && pid == destination;
      final previousMode = design;
      databaseDirection = pid.isNotEmpty && destination != pid ? 1 : 0;
      if (owner != chat) latestResult = null;
      if (pid == destination && revision != j['revision']) {
        directoryCache.remove(destination);
        directoryRequest++;
        canvasSession++;
      }
      modeRequest++;
      pendingSqlFocus = null;
      changingMode = false;
      generation++;
      workspaceIssue = null;
      workspaceRetry = null;
      createdOffer = null;
      canvasKey = GlobalKey<DesignerState>();
      chat = owner;
      restoring = true;

      project = j['project'];
      projects = j['projects'];
      retained = entriesOf(j['designs']);
      prefs = j['prefs'];

      tables = j['tables'];
      history = j['history'];
      state = Map<String, dynamic>.from(drafts[chat] ?? j['state']);
      if (keepMode != null) state['design'] = keepMode;
      final continuing =
          sameWorkspace && previousMode == design && modeClock.isAnimating;
      canvasMounted = design || (continuing && canvasMounted);
      if (!continuing) modeClock.value = design ? 1 : 0;
      saveFailed = drafts.containsKey(chat);
      if (j['nearLimit'] == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            notice(
              'Storage is nearly full. Remove unneeded chats or archived databases.',
            );
          }
        });
      }
      if ((j['pendingFiles'] ?? 0) > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          notice('A file operation needs attention. Originals were preserved.');
        });
      }
      revision = j['revision'] ?? -1;
      schemaDigest = j['schema'] ?? '';
      diagnostic = j['diagnostic'];
      selectComposer(state, pid);
      final session = state['sessions']?[pid];
      focusedDesign =
          design && (session?['table'] != null || session?['editing'] != null);
      final String sql = state['draft'] ?? '';
      // Refreshes of a live SQL editor keep the IME and manual selection.
      // Returning to a stored draft restores only its active endpoint.
      // Keep input that arrived while reloading the same chat and database.
      final lateEdit =
          cleanup != null && sameWorkspace && editor.text != cleanup.text;
      if (!lateEdit &&
          (!sameWorkspace || editor.text != sql || !editor.selection.isValid)) {
        editor.value = editValue(sql, caret: state['end'] ?? state['start']);
      }
      restoring = false;
      copyReload = null;
      setState(() => loading = false);
      if (lateEdit) edited();
      restoreScroll();
    } catch (e) {
      if (designReceipt != null && !loading) return;
      if (select != null && !loading) {
        notice('$e');
        return;
      }
      if (mounted) {
        setState(() {
          loadError = '$e';
          loading = false;
        });
      }
    } finally {
      switching = false;
      restoring = false;
      if (mounted && (select != null || designReceipt != null)) redraw(() {});
      if (mounted && loadError == null && !saveFailed) {
        scheduleMicrotask(handleTile);
      }
    }
  }

  void restoreScroll({bool newest = false}) {
    final token = generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != generation || switching) return;
      if (design) return;
      final scroll = feed;
      if (!scroll.hasClients) return;
      final num? off = state['scroll'];
      scroll.jumpTo(
        newest
            ? 0
            : (off ?? 0).toDouble().clamp(0, scroll.position.maxScrollExtent),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading && generation == 0 && loadError == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (loading || loadError != null) {
      return Scaffold(
        body: Center(
          child: loadError == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: stack([
                    Text(loadError!),
                    gap,
                    const Text(
                      'Reopen workspace to check the result without resubmitting.',
                    ),
                    gap,
                    primary(
                      'Reopen Workspace',
                      () => load(null, true, copyReload?.owner ?? chat, true),
                    ),
                  ]),
                ),
        ),
      );
    }

    final media = MediaQuery.of(context);
    final sheetOpen =
        ModalRoute.isCurrentOf(context) == false &&
        activeOrbitSheet(context) != null;
    final wide =
        media.size.width - media.padding.horizontal >= 840 &&
        media.size.height -
                media.padding.vertical -
                (sheetOpen ? 0 : media.viewInsets.vertical) >=
            math.max(410, media.textScaler.scale(14) * 24);
    final pinned = wide && panelVisible;
    return PopScope(
      // Publish the drawer's back priority even on Android releases where
      // a local history entry alone does not register a platform callback.
      canPop:
          !(scaffold.currentState?.isDrawerOpen ?? false) &&
          !saveFailed &&
          !design &&
          !switching &&
          !busy &&
          !applying,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (scaffold.currentState?.isDrawerOpen ?? false) {
          if (drawerTools.currentState?.closeSearch() == true) return;
          scaffold.currentState!.closeDrawer();
          return;
        }
        if (busy || applying || switching) return;
        if (design && !saveFailed) {
          if (!(canvasKey.currentState?.back() ?? false)) mode(false);
          return;
        }
        if (!saveFailed || switching || busy || applying) return;
        if (await confirm(
              'Keep Orbit Open',
              'Your draft is only in memory. Free some space and retry before leaving.',
              'Retry Save',
            ) &&
            mounted &&
            saveFailed) {
          await flush();
        }
      },
      child: Scaffold(
        key: scaffold,
        resizeToAvoidBottomInset: !sheetOpen,
        drawer: wide ? null : sidebar(),
        drawerScrimColor: const Color(0x510b1721),
        drawerEnableOpenDragGesture: !wide && !design && !busy,
        onDrawerChanged: (open) {
          redraw(() {});
          if (!open) drawerTools.currentState?.closeSearch(restoreFocus: false);
          if (open) {
            canvasKey.currentState?.publish();
          }
        },
        body: DisplayFeatureSubScreen(
          child: SafeArea(
            child: AbsorbPointer(
              absorbing: switching || selectingDatabase,
              child: Column(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        if (wide)
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: pinned ? 1.0 : 0.0),
                            curve: OrbitMotion.ease,
                            duration: OrbitMotion.card(context),
                            child: MediaQuery.removeViewInsets(
                              context: context,
                              removeBottom: true,
                              child: sidebar(pinned: true),
                            ),
                            builder: (context, drawer, child) {
                              if (drawer == 0) return const SizedBox.shrink();
                              return ClipRect(
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  widthFactor: drawer,
                                  child: _layer(child!, pinned, drawer),
                                ),
                              );
                            },
                          ),
                        Expanded(
                          key: const ValueKey('working-pane'),
                          child: LayoutBuilder(
                            builder: (context, box) {
                              return Column(
                                children: [
                                  if (pid.isNotEmpty &&
                                      (!available &&
                                          history.isEmpty &&
                                          project['archived'] != 1 &&
                                          editor.text.isEmpty &&
                                          !hasRecovery &&
                                          projects.isNotEmpty &&
                                          projects.every(
                                            (p) => p['archived'] == 1,
                                          )))
                                    Expanded(child: emptyWorkspace())
                                  else ...[
                                    if (!available && pid.isNotEmpty)
                                      Flexible(
                                        child: SingleChildScrollView(
                                          child: stack([
                                            Text(diagnostic!, style: strong),
                                            Wrap(
                                              children: [
                                                TextButton(
                                                  onPressed: () => load(
                                                    null,
                                                    false,
                                                    chat,
                                                    true,
                                                  ),
                                                  child: const Text('Retry'),
                                                ).responsive(),
                                                if (project['archived'] == 1)
                                                  TextButton(
                                                    onPressed: restoreCurrent,
                                                    child: Text(
                                                      'Restore Database · $name',
                                                    ),
                                                  ).responsive(),
                                                TextButton(
                                                  onPressed: databasePage,
                                                  child: const Text(
                                                    'Choose Database',
                                                  ),
                                                ).responsive(),
                                              ],
                                            ),
                                            if (editor.text.isNotEmpty)
                                              CodeBlock(editor.text),
                                            if (hasRecovery)
                                              TextButton(
                                                onPressed: recoverySheet,
                                                child: const Text(
                                                  'Unsaved Statements',
                                                ),
                                              ).responsive(),
                                          ]),
                                        ),
                                      ),

                                    Expanded(
                                      key: const ValueKey('workspace-content'),
                                      child: OrbitFrame(
                                        top: design && focusedDesign
                                            ? null
                                            : SingleChildScrollView(
                                                primary: false,
                                                padding: const EdgeInsets.only(
                                                  top: 4,
                                                ),
                                                child: workspaceHeader(wide),
                                              ),
                                        body: RepaintBoundary(
                                          child: databaseArrival(
                                            workspaceContent(box),
                                          ),
                                        ),
                                        bottom:
                                            (available || pid.isEmpty) &&
                                                (!design || !focusedDesign)
                                            ? workspaceDock(box)
                                            : null,
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
