part of 'drawer.dart';

enum _Command { actions, rename, delete }

class _ChatTarget extends StatelessWidget {
  const _ChatTarget({
    required this.open,
    required this.editable,
    required this.edit,
    required this.child,
  });
  final VoidCallback open;
  final bool editable;
  final ValueChanged<_Command> edit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void menu() => edit(_Command.actions);

    if (!editable) return OrbitInk(onTap: open, child: child);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.contextMenu): menu,
        const SingleActivator(LogicalKeyboardKey.f10, shift: true): menu,
      },
      child: Semantics(
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Rename'): () =>
              edit(_Command.rename),
          const CustomSemanticsAction(label: 'Delete'): () =>
              edit(_Command.delete),
        },
        child: OrbitInk(
          onTap: open,
          onLongPress: menu,
          onSecondaryTap: menu,
          child: child,
        ),
      ),
    );
  }
}

class _ChatSheet extends StatefulWidget {
  const _ChatSheet(this.initial, this.command, this.commit, this.refresh);
  final Json initial;
  final Future<Json> Function(String) refresh;
  final _Command command;
  final Future<void> Function(Json, String?) commit;
  @override
  State<_ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<_ChatSheet> with WidgetsBindingObserver {
  late final TextEditingController field;
  late Json scope = widget.initial;
  String? issue;
  bool busy = false, abandoned = false;
  late _Command command = widget.command;
  bool get deleting => command == _Command.delete;

  void choose(_Command next) {
    if (command != _Command.actions ||
        busy ||
        abandoned ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    setState(() => command = next);
  }

  @override
  void initState() {
    super.initState();
    final String title = scope['title'];
    field = TextEditingController.fromValue(editValue(title));
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || !mounted) return;
    abandoned = true;
    if (busy) return;
    final route = ModalRoute.of(context);
    if (route?.isCurrent == true) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    field.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy ||
        command == _Command.actions ||
        abandoned ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final text = field.text.trim();
    if (!deleting && text.isEmpty) {
      setState(() => issue = 'Enter a chat name.');
      return;
    }
    setState(() {
      busy = true;
      issue = null;
    });
    try {
      await widget.commit({...scope, 'retain': retain}, deleting ? null : text);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(deleting ? '' : text);
      }
    } catch (e) {
      if (!mounted) return;
      String message = e is Problem
          ? e.message
          : 'Could not save this change. Try again.';
      if (!abandoned && e is Problem && e.code == staleChatScope.code) {
        try {
          scope = await widget.refresh(scope['id']);
          retain = true;
        } on Problem catch (problem) {
          message = problem.message;
        } catch (_) {
          message = 'Reopen the chat actions and try again.';
        }
      }
      if (!mounted) return;
      if (abandoned) {
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
        return;
      }
      setState(() {
        busy = false;
        issue = message;
      });
    }
  }

  bool retain = true;
  String message() {
    final int count = scope['drafts'];
    final draft = count == 1 ? 'its draft' : 'its $count drafts';
    final loss = switch ((count > 0, scope['results'] == true)) {
      (true, true) => 'the chat, $draft and results',
      (true, false) => 'the chat and $draft',
      (false, true) => 'the chat and its results',
      (false, false) => 'this chat',
    };
    final designs = scope['design'] == true && !retain
        ? ' Unfinished designs and their undo history will also be deleted.'
        : '';
    return 'This permanently deletes $loss.$designs Databases stay intact.';
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: OrbitExpansion(
      alignment: Alignment.bottomCenter,
      child: OrbitSwap(
        identity: command,
        child: command == _Command.actions
            ? OrbitSheetFrame(
                title: scope['title'],
                busy: busy,
                body: orbitActions(context, const [
                  OrbitChoice(_Command.rename, 'Rename', OrbitGlyph.edit),
                  OrbitChoice(
                    _Command.delete,
                    'Delete',
                    OrbitGlyph.trash,
                    danger: true,
                  ),
                ], choose: choose),
              )
            : form(context),
      ),
    ),
  );

  Widget form(BuildContext context) => OrbitSheetFrame(
    busy: busy,
    title: deleting ? 'Delete “\u2068${scope["title"]}\u2069”?' : 'Rename Chat',
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (deleting)
          Text(message())
        else
          TextField(
            selectAllOnFocus: false,
            enableIMEPersonalizedLearning: false,
            enableSuggestions: false,
            autocorrect: false,
            smartQuotesType: SmartQuotesType.disabled,
            smartDashesType: SmartDashesType.disabled,
            autofocus: true,
            readOnly: busy,
            controller: field,
            textInputAction: TextInputAction.done,
            decoration: editorDecoration(
              context,
              label: 'Chat Name',
              error: issue,
            ),
            onChanged: (_) {
              if (issue != null) setState(() => issue = null);
            },
            onSubmitted: (_) => submit(),
          ),
        if (deleting && scope['design'] == true)
          OrbitPress(
            enabled: !busy,
            radius: BorderRadius.circular(14),
            child: CheckboxListTile(
              value: retain,
              onChanged: busy
                  ? null
                  : (v) => setState(() => retain = v ?? true),
              title: const Text('Keep Unfinished Designs'),
            ),
          ),
        if (deleting && issue != null) ...[
          gap,
          Semantics(
            liveRegion: true,
            child: Text(
              issue!,
              style: TextStyle(color: destructiveInk(context)),
            ),
          ),
        ],
        if (busy) ...[gap, const LinearProgressIndicator()],
      ],
    ),
    actions: [
      cancelAction(context, busy: busy, autofocus: deleting),
      if (deleting)
        Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) =>
              event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter
              ? KeyEventResult.handled
              : KeyEventResult.ignored,
          child: redButton('Delete Chat', busy ? null : submit),
        )
      else
        primary('Save', busy ? null : submit),
    ],
  );
}
