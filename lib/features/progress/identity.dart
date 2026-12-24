import 'package:flutter/material.dart';

import '../../domain/models.dart';
import '../../ui/action_surfaces.dart';
import '../../ui/controls.dart';
import '../../ui/orbit_icons.dart';
import '../../ui/panels.dart';
import 'portrait.dart';
import '../../ui/orbit_controls.dart';

typedef SaveIdentityField = Future<void> Function(String key, String value);
typedef ChooseIdentityPhoto = Future<String?> Function(BuildContext sheet);

class IdentityEditor extends StatefulWidget {
  const IdentityEditor({
    super.key,
    required this.prefs,
    required this.portrait,
    required this.save,
    required this.pick,
  });

  final Json prefs;
  final Widget Function() portrait;
  final SaveIdentityField save;
  final ChooseIdentityPhoto pick;

  @override
  State<IdentityEditor> createState() => _IdentityEditorState();
}

class _IdentityEditorState extends State<IdentityEditor> {
  final editButton = FocusNode();
  bool interacting = false;
  String? photoError;
  String get name => widget.prefs['name'] ?? '';

  @override
  void dispose() {
    editButton.dispose();
    super.dispose();
  }

  Future<void> editName() async {
    if (interacting || ModalRoute.isCurrentOf(context) != true) return;
    setState(() => interacting = true);
    try {
      final result = await showOrbitSheet<String>(
        context: context,
        guarded: true,
        builder: (_) => OrbitNameSheet(
          title: 'Edit Name',
          label: 'Display Name (Optional)',
          initial: name,
          optional: true,
          commit: (_, value) async {
            if (!mounted) throw const Problem('Reopen Settings.');
            if (name != value) await widget.save('name', value);
            return value;
          },
        ),
      );
      if (mounted && result != null) setState(() {});
    } finally {
      if (mounted) setState(() => interacting = false);
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        editButton.requestFocus();
      }
    }
  }

  Future<void> photoOptions(BuildContext anchor) async {
    if (interacting) return;
    setState(() => interacting = true);
    final original = widget.prefs['avatar'];
    try {
      final pick = await orbitMenu<bool>(anchor, [
        const OrbitChoice(true, 'Choose Photo', OrbitGlyph.photo),
        if ((original ?? '') != '')
          const OrbitChoice(
            false,
            'Remove Photo',
            OrbitGlyph.trash,
            danger: true,
          ),
      ], title: 'Profile Photo');
      if (!mounted ||
          pick == null ||
          original != widget.prefs['avatar'] ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      setState(() => photoError = null);
      if (!pick) {
        final remove = await showOrbitSheet<bool>(
          context: context,
          builder: (c) => OrbitSheetFrame(
            title: 'Remove Photo?',
            body: const Text(
              'Only Orbit’s copy will be removed. The original stays on your device.',
            ),
            actions: [
              cancelAction(c, autofocus: true),
              redButton('Remove Photo', () => closeOrbitSheet(c, true)),
            ],
          ),
        );
        if (remove != true ||
            !mounted ||
            original != widget.prefs['avatar'] ||
            ModalRoute.isCurrentOf(context) != true) {
          return;
        }
        try {
          await widget.save('avatar', '');
          if (mounted) setState(() {});
        } catch (_) {
          if (mounted) {
            setState(
              () => photoError = 'Could not remove the photo. Try again.',
            );
          }
        }
        return;
      }
      final image = await widget.pick(context);
      if (!mounted ||
          image == null ||
          original != widget.prefs['avatar'] ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      await widget.save('avatar', image);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        setState(
          () => photoError =
              'Choose a local photo up to 8 MiB and 64 megapixels. Your previous photo is unchanged.',
        );
      }
    } finally {
      if (mounted) setState(() => interacting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = name.isEmpty ? 'Add Name' : name;
    return PopScope(
      canPop: !interacting,
      child: Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 10),
        child: Column(
          children: [
            Builder(
              builder: (anchor) => SettingsPortrait(
                photo: widget.portrait(),
                label: 'Change Photo',
                onTap: () => photoOptions(anchor),
              ),
            ),
            const SizedBox(height: 4),
            if (photoError != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  photoError!,
                  style: TextStyle(color: destructiveInk(context)),
                ),
              ),
            Semantics(
              button: true,
              label: name.isEmpty ? label : 'Edit name, $label',
              excludeSemantics: true,
              onTap: editName,
              child: OrbitInk(
                focusNode: editButton,
                borderRadius: BorderRadius.circular(14),
                onTap: editName,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 24),
                      Flexible(
                        child: OrbitSwap(
                          identity: label,
                          child: Text(
                            label,
                            style: heading.copyWith(
                              fontSize: name.isEmpty ? 19 : 22,
                              fontWeight: name.isEmpty
                                  ? FontWeight.w500
                                  : FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      OrbitIcon(
                        OrbitGlyph.edit,
                        size: 17,
                        color: muted(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
