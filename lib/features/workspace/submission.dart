part of '../../app/workspace.dart';

extension _Submission on _WorkspaceState {
  void offer(String sql, {String? source, String? sourceName}) async {
    if (!available || busy || switching) return;
    final stamp = epoch;
    if (source != null &&
        source != pid &&
        !await confirm(
          'Use In Another Database?',
          'Source · ${sourceName ?? source}\nDestination · $name\nCheck all names before running.',
          'Use Here',
        )) {
      return;
    }
    final origin = generation;
    if (editor.text.isNotEmpty &&
        editor.text != sql &&
        !await confirm(
          'Replace Draft?',
          'Your current unsent SQL will be replaced.',
          'Replace',
        )) {
      return;
    }
    if (!mounted || origin != generation || switching || stamp != epoch) return;
    await mode(false);
    if (!mounted || design || origin != generation) return;
    state.remove('delivery');
    state.remove('deliveryScope');
    state['draftTarget'] = pid;
    state['draftName'] = name;
    editor.value = TextEditingValue(
      text: sql,
      selection: TextSelection.collapsed(offset: sql.length),
    );
    focusComposer();
  }

  Future<void> refresh({bool schemaChanged = false}) async {
    final token = ++historyRequest;
    final origin = generation;
    final projectId = pid;
    bool stale() =>
        !mounted ||
        token != historyRequest ||
        origin != generation ||
        pid != projectId ||
        switching ||
        loading;
    if (schemaChanged) {
      final Json j = await ask('home');
      if (stale() || j['project']['id'] != projectId) return;
      if (j['revision'] != revision || j['schema'] != schemaDigest) {
        await load(null, true, chat, true);
        return;
      }
      redraw(() {
        tables = j['tables'];
        revision = j['revision'] ?? -1;
        schemaDigest = j['schema'] ?? '';
        diagnostic = j['diagnostic'];
        history = j['history'];
        projects = j['projects'];
        project = j['project'];
        historyRequest++;
      });
      return;
    }
    final List<Attempt> rows = await ask('history');
    if (!stale()) {
      redraw(() {
        history = rows;
        historyRequest++;
      });
    }
  }

  Future<bool> commitWrite(
    Review operation,
    bool Function() current, {
    required bool direct,
  }) async {
    final result = await actions.submit<Review, Attempt>(
      current: () =>
          mounted &&
          foreground &&
          current() &&
          operation.project == pid &&
          operation.chat == chat &&
          operation.revision == revision,
      inspect: () async => decideWrite(operation, name),
      confirmLoss: (warning) =>
          confirm(warning.title, warning.impact, warning.verb, danger: true),
      writeOnce: (checked) async {
        debounce?.cancel();
        await writing;
        if (!mounted || !foreground || !current() || saveFailed) {
          throw const Problem('The draft changed. Try again.');
        }
        redraw(() => applying = true);
        return await ask('apply', {
              'review': checked,
              'direct': direct,
              'requireComposer': !direct,
              'turn': state['turn'],
            })
            as Attempt;
      },
    );
    if (result is OrbitNoWrite<Attempt>) {
      if (result.reason == OrbitExit.cancelled) return false;
      throw Problem(
        result.message ?? 'The draft changed. Reopen it before saving.',
      );
    }
    final outcome = (result as OrbitWorkerReply<Attempt>).reply;
    if (outcome.id != operation.id || outcome.error != null) {
      throw const Problem('Reopen the database to check this change.');
    }
    return true;
  }

  Future<void> execute(Statement plan) async {
    if (busy ||
        applying ||
        switching ||
        changingMode ||
        loading ||
        diagnostic != null ||
        !foreground) {
      return;
    }
    if (!available) {
      databases();
      return;
    }
    if (draftTarget != pid) {
      notice('Select the original database before running this draft.');
      return;
    }
    final linked = state['delivery'] != null;
    final stamp = epoch, owner = chat, target = pid, origin = generation;
    final sent = editor.text;
    final attempt = uid();
    bool current() =>
        mounted &&
        foreground &&
        !cancelled &&
        stamp == epoch &&
        origin == generation &&
        owner == chat &&
        target == pid &&
        editor.text == sent;
    cancelled = false;
    focus.unfocus();
    redraw(() => busy = true);
    try {
      if (!await flush() || !current()) return;
      if (linked) {
        final Json? draft = state['canvases']?[target];
        if (draft == null) {
          throw const Problem(
            'This Design draft is no longer current. Open the latest version in Design.',
          );
        }
        if (state['deliveryScope'] != null) {
          final Review ready = await ask('reviewDesign', {
            'draft': draft,
            'subject': state['deliveryScope'],
            'attempt': attempt,
          });
          plan = ready.plan;
        } else {
          final List<Statement> steps = await ask('preview', {'draft': draft});
          plan = steps.first;
        }
        if (!current()) return;
        if (plan.source != sent || digest(plan.design) != state['delivery']) {
          throw const Problem(
            'The linked draft changed. Check the latest changes in Design before continuing.',
          );
        }
      }
      final result = await ask('submit', {
        'plan': plan,
        'attempt': attempt,
        'revision': revision,
        'turn': state['turn'],
      });
      if (!mounted || owner != chat || target != pid) return;
      if (result is Review) {
        if (!current() || !await commitWrite(result, current, direct: false)) {
          return;
        }
        await reconcileWrite(attempt);
        return;
      }
      if (result is CatalogCommand) {
        if (result.kind == CommandKind.create) {
          if (!current()) return;
          redraw(() => applying = true);
          final String created = await ask('createReviewed', {
            'sql': plan.sql,
            'attempt': attempt,
            'turn': state['turn'],
          });
          await reconcileWrite(attempt);
          if (mounted &&
              pid != created &&
              history.any((a) => a.id == attempt && a.error == null)) {
            redraw(
              () => createdOffer = (
                attempt: attempt,
                origin: target,
                id: created,
                name: result.name!,
              ),
            );
          }
        } else {
          // The owner and submitted text moved atomically in _recordSwitch.
          // Do not autosave the departing editor over the restored composer.
          latestResult = attempt;
          redraw(() => busy = false);
          await load(null, true, chat, true);
          if (mounted && chat == owner && loadError == null) {
            restoreScroll(newest: true);
          }
        }
        return;
      }
      if (result is Attempt &&
          result.id == attempt &&
          result.error == null &&
          current()) {
        editor.clear();
        await save();
      }
      latestResult = attempt;
      await refresh();
      restoreScroll(newest: true);
    } catch (e) {
      if (!mounted || owner != chat || target != pid) return;
      if (applying) {
        await reconcileWrite(attempt, issue: e);
        return;
      }
      if (editor.text != sent && sent.trim().isNotEmpty) keepSubmission(sent);
      latestResult = attempt;
      await safe(() => refresh(schemaChanged: true));
      if (!history.any((a) => a.id == attempt)) notice('$e');
      restoreScroll(newest: true);
    } finally {
      if (mounted) {
        redraw(() {
          applying = false;
          busy = false;
        });
        handleTile();
      }
    }
  }

  // Load the durable outcome and matching draft together, never replay a
  // submission or clear an unrelated draft on an ambiguous acknowledgement.
  Future<void> reconcileWrite(String id, {Object? issue}) async {
    if (!mounted) return;
    latestResult = id;
    redraw(() {
      applying = false;
      busy = false;
    });
    final direct = design;
    await load(null, true, chat, true, direct ? id : null);
    if (!mounted || loadError != null) return;
    final match = history.where((a) => a.id == id).firstOrNull;
    if (match == null) {
      if (direct) return;
      notice(
        diagnostic ??
            (issue is Problem
                ? issue.message
                : 'Could not confirm this change. Check the result before trying again.'),
        retry: () => load(null, true, chat, true),
      );
    } else if (match.error != null && design) {
      notice(match.error!);
    }
    restoreScroll(newest: true);
  }
}
