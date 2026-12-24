import 'dart:ui' as ui show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import '../../ui/orbit_controls.dart';

/// An inactive cell is a label. Only the focused cell mounts an inline field.
/// The parent supplies its one controller and focus node after a successful
/// activation. A null controller makes this cell inactive. A null callback
/// means the value has no safe write target and can only be inspected.
class InlineCell extends StatelessWidget {
  const InlineCell({
    required super.key,
    required this.coordinate,
    this.hint = 'Value',
    this.hasNext = true,
    required this.display,
    this.spoken,
    required this.onActivate,
    this.onActivateAt,
    required this.onChanged,
    required this.onCommit,
    required this.onCancel,
    required this.onPrevious,
    this.controller,
    this.focusNode,
    this.keyboardType = TextInputType.text,
    this.edited = false,
    this.numeric = false,
    this.multiline = false,
    this.placeholder = false,
    this.invalid = false,
    this.readOnlyReason,
    this.inspect,
    this.deleted = false,
  });

  final String coordinate, hint;
  final bool hasNext;
  final String display;
  final String? spoken;
  final VoidCallback? onActivate;
  final ValueChanged<int>? onActivateAt;
  final ValueChanged<String> onChanged;
  final VoidCallback onCommit;
  final VoidCallback onCancel, onPrevious;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final TextInputType keyboardType;
  final bool edited;
  final bool numeric;
  final bool multiline;
  final bool placeholder;
  final bool invalid;
  final String? readOnlyReason;
  final VoidCallback? inspect;
  final bool deleted;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final editing = controller != null && onActivate != null;
    final outline = invalid ? colors.error : colors.primary;
    final align = numeric ? TextAlign.end : TextAlign.start;
    final style = TextStyle(
      fontSize: 14,
      decoration: deleted ? TextDecoration.lineThrough : null,
      height: 1.3,
      color: placeholder && !editing
          ? colors.onSurfaceVariant
          : colors.onSurface,
      fontStyle: placeholder && !editing ? FontStyle.italic : FontStyle.normal,
      fontFeatures: numeric ? const [ui.FontFeature.tabularFigures()] : null,
    );
    final styleBox = BoxDecoration(
      color: edited || editing || invalid
          ? outline.withValues(alpha: .08)
          : colors.onSurface.withValues(alpha: .035),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: editing || invalid ? outline : colors.onSurfaceVariant,
        width: editing || invalid ? 1.8 : 1,
      ),
    );
    final field = controller;
    if (field != null && editing) {
      void commit() {
        final composing = field.value.composing;
        if (composing.isValid && !composing.isCollapsed) return;
        onCommit();
      }

      return DecoratedBox(
        decoration: styleBox,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.tab): commit,
            const SingleActivator(LogicalKeyboardKey.tab, shift: true):
                onPrevious,
            const SingleActivator(LogicalKeyboardKey.enter): commit,
            const SingleActivator(LogicalKeyboardKey.escape): onCancel,
            if (multiline)
              const SingleActivator(LogicalKeyboardKey.enter, shift: true): () {
                final selection = field.selection;
                if (!selection.isValid || !field.value.composing.isCollapsed) {
                  return;
                }
                field.value = field.value.replaced(
                  TextRange(start: selection.start, end: selection.end),
                  '\n',
                );
                onChanged(field.text);
              },
          },
          child: Semantics(
            label: coordinate,
            hint: edited ? 'Unsaved Change' : null,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextField(
                selectAllOnFocus: false,
                // A row has only one active input. Move the existing Android
                // text client with it so Next keeps the IME connected.
                key: GlobalObjectKey(field),
                enableIMEPersonalizedLearning: false,
                enableSuggestions: false,
                autocorrect: false,
                smartQuotesType: SmartQuotesType.disabled,
                smartDashesType: SmartDashesType.disabled,
                controller: field,
                // Destination validation decides whether the current edit ends.
                onTapOutside: (_) {},
                focusNode: focusNode,
                autofocus: false,
                scrollPadding: const EdgeInsets.all(4),
                maxLines: multiline ? 2 : 1,
                minLines: 1,
                style: style,
                textAlign: align,
                keyboardType: multiline
                    ? TextInputType.multiline
                    : keyboardType,
                textInputAction: hasNext
                    ? TextInputAction.next
                    : TextInputAction.done,
                cursorColor: colors.primary,
                showCursor: true,

                onChanged: onChanged,
                onEditingComplete: commit,
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: style.copyWith(color: colors.onSurfaceVariant),
                  hintMaxLines: 1,
                  isCollapsed: true,
                  border: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                textAlignVertical: TextAlignVertical.center,
              ),
            ),
          ),
        ),
      );
    }
    // Hit-test the displayed paragraph before replacing it with the editor.
    // Keyboard and accessibility activation use the ordinary end caret.
    BuildContext? paragraph;
    int? tapped;
    void locate(TapUpDetails details) {
      final label = paragraph;
      if (label == null || !label.mounted) return;
      final render = label.findRenderObject();
      if (render is RenderParagraph && render.hasSize) {
        final local = render.globalToLocal(details.globalPosition);
        tapped = render.getPositionForOffset(local).offset;
      }
    }

    final actionHint = onActivate == null
        ? 'Read only. $readOnlyReason Inspect value.'
        : 'Edit Cell';
    return Semantics(
      button: onActivate != null,
      readOnly: onActivate == null,
      label: coordinate,
      value: spoken ?? display,
      hint: edited ? "Unsaved change. $actionHint" : actionHint,
      onTap: onActivate ?? inspect,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: styleBox,
          child: Stack(
            fit: StackFit.expand,
            children: [
              OrbitInk(
                onTapUp: onActivateAt == null ? null : locate,
                onTap: onActivateAt == null
                    ? onActivate ?? inspect
                    : () {
                        final offset = tapped;
                        tapped = null;
                        if (offset == null) {
                          onActivate?.call();
                        } else {
                          onActivateAt!(offset);
                        }
                      },
                canRequestFocus: onActivate != null || inspect != null,
                excludeFromSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Align(
                    alignment: numeric
                        ? AlignmentDirectional.centerEnd
                        : AlignmentDirectional.centerStart,
                    child: Builder(
                      builder: (c) {
                        paragraph = c;
                        return Text(
                          display,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (edited)
                PositionedDirectional(
                  top: 4,
                  end: 4,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.primary,
                      ),
                      child: const SizedBox.square(dimension: 5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
