part of '../../app/workspace.dart';

extension _DesignBridge on _WorkspaceState {
  Future<void> mode(bool target) async {
    if (switching ||
        selectingDatabase ||
        loading ||
        busy ||
        applying ||
        editingChat ||
        target == design) {
      return;
    }
    if (target && !available) {
      databases(() => mode(true));
      return;
    }
    // A tab change stays in the same owner. Publish the current state
    // synchronously, then serialize its save alongside the reversible motion.
    final ticket = ++modeRequest;
    keyboardChat = null;
    pendingSqlFocus = null;
    if (!target) canvasKey.currentState?.suspend();
    focus.unfocus();
    redraw(() {
      changingMode = true;
      epoch++;
      state['design'] = target;
      canvasMounted |= target;
      focusedDesign = target && state['sessions']?[pid]?['table'] != null;
    });
    // The ticker belongs to the visible workspace. Its cancellation or
    // muting must never hold the persistence guard or block the next tap.
    if (still(context) || !TickerMode.valuesOf(context).enabled) {
      modeClock.value = target ? 1 : 0;
    } else if (target) {
      modeClock.forward();
    } else {
      modeClock.reverse();
    }
    try {
      await save();
    } finally {
      if (mounted && ticket == modeRequest) redraw(() => changingMode = false);
    }
    if (!mounted || ticket != modeRequest) return;
    if (!target) restoreScroll();
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && ticket == modeRequest) handleTile();
  }

  Widget designer() {
    final origin = generation;
    final target = pid;
    final owner = chat;
    final key = '$owner/$target';
    bool current() =>
        mounted &&
        !switching &&
        !loading &&
        origin == generation &&
        owner == chat &&
        target == pid;
    return Designer(
      key: canvasKey,
      pid: pid,
      chat: chat,
      name: name,
      revision: revision,
      schema: schemaDigest,
      tables: tables,
      refreshDock: () {
        if (current() && design) redraw(() {});
      },
      saved: state,
      unsaved: saveFailed,
      writing: applying,
      session: canvasSession,
      returnToSql: () async {
        await mode(false);
        if (mounted && !design) focusComposer();
      },
      forget: (id) => designHistories.remove('$key/$id'),
      history: (id) => designHistories['$key/$id'],
      remember: (id, history) {
        designHistories.remove('$key/$id');
        if (designHistories.length >= 6) {
          designHistories.remove(designHistories.keys.first);
        }
        designHistories['$key/$id'] = history;
      },
      ask: (op, args) async {
        if (!current()) throw const Problem('Reopen the selected database.');
        final response = await widget.repo.call(op, target, {
          ...args,
          '_chat': owner,
        });
        if (!current()) throw const Problem('The database selection changed.');
        return response;
      },
      flush: flush,

      commit: (draft, subject, attempt) async {
        if (!current() ||
            draft['pid'] != target ||
            draft['chat'] != owner ||
            draft['revision'] != revision ||
            draft['schema'] != schemaDigest) {
          throw const Problem(
            'This draft belongs to an earlier workspace. Reopen it before saving.',
          );
        }
        return commitDesign(draft, subject, attempt);
      },
      onFocused: (focused) {
        if (current() && design && focusedDesign != focused) {
          redraw(() => focusedDesign = focused);
        }
      },
      reload: () => load(null, false, chat, true),
      confirm: (title, body, label) =>
          confirm(title, body, label, danger: true),
      stop: widget.repo.stop,
      onDraft: (draft, layout, session) {
        if (!mounted ||
            editingChat ||
            applying ||
            loading ||
            generation != origin ||
            chat != owner ||
            pid != target) {
          return;
        }
        final canvases = Json.from(state['canvases'] ?? {});
        if (draft == null) {
          canvases.remove(target);
        } else {
          canvases[target] = draft;
        }
        state['sessions'] = <String, dynamic>{
          ...?state['sessions'] as Map<String, dynamic>?,
          target: session,
        };
        state.addAll(layout);
        state['canvases'] = canvases;
        schedule();
      },
    );
  }

  Future<String?> commitDesign(
    Json frozen,
    String subject,
    String attempt,
  ) async {
    if (!mounted ||
        switching ||
        changingMode ||
        busy ||
        !design ||
        !available ||
        !foreground) {
      throw const Problem('Finish the current operation first.');
    }
    final stamp = epoch, target = pid, owner = chat, origin = generation;
    final signature = digest(frozen);
    bool current() =>
        mounted &&
        design &&
        foreground &&
        !switching &&
        target == pid &&
        owner == chat &&
        stamp == epoch &&
        generation == origin &&
        frozen['pid'] == target &&
        frozen['chat'] == owner &&
        frozen['revision'] == revision &&
        frozen['schema'] == schemaDigest &&
        digest(state['canvases']?[target]) == signature;
    redraw(() => busy = true);
    try {
      if (!await flush()) {
        throw const Problem('Save your local draft before continuing.');
      }
      if (!current()) throw const Problem('This draft changed. Reopen it.');
      final Review op = await ask('reviewDesign', {
        'draft': frozen,
        'subject': subject,
        'attempt': attempt,
      });
      if (!current() ||
          op.id != attempt ||
          op.plan.visual?['subject'] != subject ||
          digest(op.plan.visual!['draft']) != signature) {
        throw const Problem('Draft changed. Nothing was saved.');
      }
      if (!await commitWrite(op, current, direct: true)) return null;
      designHistories.remove('$owner/$target/$subject');
      await reconcileWrite(attempt);
      if (mounted &&
          chat == owner &&
          pid == target &&
          loadError == null &&
          history.any((item) => item.id == attempt && item.error == null)) {
        return attempt;
      }
      throw EditUncertain(attempt);
    } catch (e) {
      // A structured constraint rejection precedes COMMIT. Keep the
      // exact editor alive for the field-level correction.
      if (!applying || e is EditRejected) rethrow;
      await reconcileWrite(attempt, issue: e);
      if (!mounted || chat != owner || pid != target || loadError != null) {
        throw EditUncertain(attempt);
      }
      final terminal = history.where((item) => item.id == attempt).firstOrNull;
      if (terminal == null) throw EditUncertain(attempt);
      if (terminal.error != null) throw Problem(terminal.error!);
      return attempt;
    } finally {
      if (mounted) {
        redraw(() {
          busy = false;
          applying = false;
        });
        handleTile();
      }
    }
  }
}
