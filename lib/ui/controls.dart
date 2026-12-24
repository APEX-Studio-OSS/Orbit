import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../domain/models.dart';
import 'orbit_icons.dart';
import 'grid_geometry.dart';
import 'orbit_controls.dart';
export 'floating_frame.dart';
export 'orbit_controls.dart'
    show
        OrbitInk,
        OrbitPress,
        OrbitButtonMotion,
        OrbitTileMotion,
        OrbitIconMotion;

const sky = Color(0xff82d8ff),
    ink = Color(0xff102336),
    night = Color(0xff0b121c);
const mono = TextStyle(fontFamily: 'monospace', fontSize: 14, height: 1.43);
const heading = TextStyle(
  fontSize: 17,
  height: 22 / 17,
  fontWeight: FontWeight.w600,
  letterSpacing: -.25,
);
const strong = TextStyle(
  fontSize: 15,
  height: 20 / 15,
  fontWeight: FontWeight.w600,
);
const gap = SizedBox(height: 14);
bool dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color linkColor(BuildContext c) =>
    dark(c) ? const Color(0xff80d8ff) : const Color(0xff00678d);
Color muted(BuildContext c) =>
    dark(c) ? const Color(0xffb2c3d2) : const Color(0xff516579);
Color panel(BuildContext c) => dark(c) ? const Color(0xff141f2c) : Colors.white;
Color tint(BuildContext c) =>
    dark(c) ? const Color(0xff1d2a39) : const Color(0xffedf3f9);
Color line(BuildContext c) =>
    dark(c) ? const Color(0xff2b3d4e) : const Color(0xffdce6ef);
bool still(BuildContext c) => OrbitMotion.reduced(c);

/// Seed a new editing session once. Do not normalize a live selection or
/// composing region on focus, layout, keyboard movement or validation.
TextEditingValue editValue(String text, {Object? caret}) {
  var offset = caret is int && caret >= 0 && caret <= text.length
      ? caret
      : text.length;
  if (offset > 0 &&
      offset < text.length &&
      (text.codeUnitAt(offset) & 0xfc00) == 0xdc00 &&
      (text.codeUnitAt(offset - 1) & 0xfc00) == 0xd800) {
    offset++;
  }
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: offset),
  );
}

ThemeData theme(Brightness b) {
  final d = b == Brightness.dark;
  final accent = d ? const Color(0xff80d8ff) : const Color(0xff00678d);
  final base = d ? night : const Color(0xfff5f8fd);
  final type = d ? const Color(0xffedf6ff) : ink;
  final colors = ColorScheme.fromSeed(seedColor: sky, brightness: b).copyWith(
    primary: accent,
    surface: d ? const Color(0xff141f2c) : Colors.white,
    outlineVariant: d ? const Color(0xff2b3d4e) : const Color(0xffdce6ef),
    onSurface: type,
    onSurfaceVariant: d ? const Color(0xffb2c3d2) : const Color(0xff516579),
    surfaceContainerHigh: d ? const Color(0xff1d2a39) : const Color(0xffe3eef8),
  );
  return ThemeData(
    useMaterial3: true,
    focusColor: accent.withValues(alpha: .22),
    hoverColor: accent.withValues(alpha: .09),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        side: focusRim(accent),
        animationDuration: const Duration(milliseconds: 125),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        animationDuration: const Duration(milliseconds: 125),
        foregroundColor: actionInk,
        backgroundColor: d ? const Color(0xff72d3ff) : const Color(0xff82d8ff),
        shape: const StadiumBorder(),
      ),
    ),
    dialogTheme: DialogThemeData(
      elevation: 0,
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surface,
      hintStyle: TextStyle(color: colors.onSurfaceVariant),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: d ? const Color(0xff829bb4) : const Color(0xff718397),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: accent, width: 2),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      elevation: 2,
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      elevation: 0,
      modalElevation: 0,
    ),
    brightness: b,
    scaffoldBackgroundColor: base,
    colorScheme: colors,
    fontFamily: 'sans-serif',
    textTheme: TextTheme(
      bodyMedium: TextStyle(
        fontFamily: 'sans-serif',
        fontSize: 14,
        height: 20 / 14,
        color: type,
      ),
      bodyLarge: TextStyle(fontFamily: 'sans-serif', fontSize: 14, color: type),
    ),
    chipTheme: ChipThemeData(
      side: BorderSide(
        color: d ? const Color(0xff374250) : const Color(0xffd7e1ed),
      ),
      selectedColor: accent.withValues(alpha: .16),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(color: type, fontSize: 15),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? accent : null,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? (d ? ink : Colors.white)
            : null,
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        animationDuration: const Duration(milliseconds: 125),
        textStyle: const TextStyle(
          fontFamily: 'sans-serif',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        animationDuration: const Duration(milliseconds: 125),
        textStyle: const TextStyle(
          fontFamily: 'sans-serif',
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
  );
}

WidgetStateProperty<BorderSide?> focusRim(Color color) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: color, width: 2)
          : null,
    );

ButtonStyle selectorStyle(BuildContext context) => TextButton.styleFrom(
  backgroundColor: dark(context)
      ? const Color(0xff13364b)
      : const Color(0xffe2f3ff),
  foregroundColor: linkColor(context),
  padding: const EdgeInsets.symmetric(horizontal: 10),
  minimumSize: const Size(48, 36),
  shape: const StadiumBorder(),
).copyWith(side: focusRim(linkColor(context)));

/// Lightly tinted two-stop fill. No per-row filters or backdrop readback.
class OrbitGlass extends StatelessWidget {
  const OrbitGlass(
    this.child, {
    super.key,
    this.inputFocus,
    this.blend = 0,
    this.radius = 28,
    this.margin = EdgeInsets.zero,
  });
  final Widget child;
  final EdgeInsetsGeometry margin;
  final double radius;
  final FocusNode? inputFocus;
  final double blend;
  @override
  Widget build(BuildContext context) {
    final focus = inputFocus;
    if (focus == null) return _panel(context, child, 0);
    return ListenableBuilder(
      listenable: focus,
      child: child,
      builder: (context, content) => TweenAnimationBuilder<double>(
        duration: OrbitMotion.selection(context),
        curve: OrbitMotion.ease,
        tween: Tween(end: focus.hasFocus ? 1.0 : 0.0),
        child: content,
        builder: (c, value, child) => _panel(c, child!, value),
      ),
    );
  }

  Widget _panel(BuildContext context, Widget content, double focused) {
    final solid = MediaQuery.highContrastOf(context) || still(context);
    final surface = panel(context),
        rim = dark(context) ? const Color(0xff354655) : const Color(0xffdce6ef);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            surface.withValues(alpha: solid ? 1 : .98),
            Color.alphaBlend(
              sky.withValues(alpha: .055),
              surface,
            ).withValues(alpha: solid ? 1 : .94),
          ],
        ),
        border: Border.all(
          color: Color.lerp(
            solid
                ? muted(context)
                : inputFocus != null
                ? Color.lerp(line(context), rim, blend)!
                : rim,
            linkColor(context).withValues(alpha: .65),
            focused,
          )!,
          width: solid
              ? 1.4
              : inputFocus != null
              ? 1.0 - .2 * blend
              : .85,
          strokeAlign: BorderSide.strokeAlignOutside,
        ),
        boxShadow: solid
            ? null
            : [
                BoxShadow(
                  color: const Color(
                    0xff31506d,
                  ).withValues(alpha: .10 + .025 * blend),
                  // Keep the blur kernel fixed through tab reversals.
                  // Color, elevation and the outline still follow the dock.
                  blurRadius: 18,
                  offset: Offset(0, 4 + blend),
                ),
              ],
      ),
      child: Material(type: MaterialType.transparency, child: content),
    );
  }
}

class Surface extends StatelessWidget {
  final Widget child;
  final bool blue;
  final double radius;
  const Surface(this.child, {super.key, this.blue = false, this.radius = 24});
  @override
  Widget build(BuildContext context) {
    return Material(
      color: blue ? actionColor(context) : panel(context),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: blue ? BorderSide.none : BorderSide(color: line(context)),
      ),
      child: child,
    );
  }
}

const actionInk = Color(0xff062f46);
Color actionColor(BuildContext context) =>
    dark(context) ? const Color(0xff72d3ff) : const Color(0xff82d8ff);

Widget action(
  OrbitGlyph icon,
  String label,
  VoidCallback? tap, {
  Color? color,
}) => OrbitAction(
  label: label,
  icon: icon,
  onPressed: tap,
  color: color,
  size: icon == OrbitGlyph.menu || icon == OrbitGlyph.compose
      ? 23.75
      : icon == OrbitGlyph.back
      ? 20
      : 21,
);
Widget primary(String label, VoidCallback? tap, {OrbitGlyph? icon}) => Builder(
  builder: (c) => TextButton(
    onPressed: tap,
    style: TextButton.styleFrom(
      animationDuration: OrbitMotion.press(c),
      foregroundColor: actionInk,
      backgroundColor: actionColor(c),
      disabledForegroundColor: muted(c),
      disabledBackgroundColor: tint(c),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      minimumSize: const Size(48, 40),
      tapTargetSize: MaterialTapTargetSize.padded,
      shape: const StadiumBorder(),
    ),
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 7,
      children: [
        if (icon != null)
          OrbitIcon(icon, color: tap == null ? muted(c) : actionInk, size: 18),
        Text(
          label,
          textAlign: TextAlign.center,
          style: strong.copyWith(fontSize: 14),
        ),
      ],
    ),
  ).responsive(),
);
Widget option(
  OrbitGlyph icon,
  String title,
  VoidCallback tap, {
  String? detail,
  bool danger = false,
}) => ListTile(
  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
  minTileHeight: 50,
  trailing: OrbitIcon(icon, color: danger ? const Color(0xffe75454) : null),
  title: Text(title, style: strong),
  subtitle: detail == null ? null : Text(detail),
  onTap: tap,
  shape: const StadiumBorder(),
).responsive();

/// A lightweight, non-floating edit affordance shared by named objects.
InputDecoration editorDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  String? error,
}) => InputDecoration(
  labelText: label,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  hintText: hint,
  errorText: error,
  errorMaxLines: 5,
  labelStyle: TextStyle(fontSize: 14, color: muted(context)),
  hintStyle: TextStyle(fontSize: 15, color: muted(context)),
  isDense: true,
  filled: true,
  fillColor: panel(context),
  constraints: const BoxConstraints(minHeight: 48),
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: controlEdge(context)),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: linkColor(context), width: 2),
  ),
);

Widget field(
  String label,
  ValueChanged<String> change, {
  String initial = '',
  bool focus = false,
  int lines = 1,
  Key? key,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: TextFormField(
    selectAllOnFocus: false,
    enableIMEPersonalizedLearning: false,
    enableSuggestions: false,
    autocorrect: false,
    smartQuotesType: SmartQuotesType.disabled,
    smartDashesType: SmartDashesType.disabled,
    key: key,
    initialValue: initial,
    autofocus: focus,
    onChanged: change,
    maxLines: lines,
    decoration: InputDecoration(labelText: label),
  ),
);
Widget dropdown(
  String label,
  Iterable<String> options,
  String value,
  ValueChanged<String> change, {
  String empty = 'None',
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: OrbitPress(
    enabled: true,
    radius: BorderRadius.circular(18),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$value'),
      isExpanded: true,
      borderRadius: BorderRadius.circular(22),
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final s in options)
          DropdownMenuItem(
            value: s,
            child: Text(s.isEmpty ? empty : s, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => change(v!),
    ),
  ),
);

class CodeBlock extends StatelessWidget {
  final String sql;
  const CodeBlock(this.sql, {super.key});
  @override
  Widget build(BuildContext context) {
    final tokens = RegExp(
      r"'(?:''|[^'])*'|\b(?:select|use|from|left|join|as|order|by|group|inner|on|limit|where|distinct|avg|having|is|in|and|or|create|table|integer|primary|key|references|null|update|set|drop|insert|into|values|delete|alter|add|column|count|sum|desc|asc|text|check|unique|not|between)\b|\b\d+\b",
      caseSensitive: false,
    );
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in tokens.allMatches(sql)) {
      spans.add(TextSpan(text: sql.substring(last, m.start)));
      spans.add(
        TextSpan(
          text: m[0],
          style: TextStyle(
            color: m[0]!.startsWith("'")
                ? (dark(context)
                      ? const Color(0xff86dfc1)
                      : const Color(0xff097654))
                : linkColor(context),
          ),
        ),
      );
      last = m.end;
    }
    spans.add(TextSpan(text: sql.substring(last)));
    return SelectableText.rich(
      TextSpan(children: spans),
      style: mono,
      textDirection: TextDirection.ltr,
    );
  }
}

class CopyControl extends StatefulWidget {
  const CopyControl(
    this.value, {
    super.key,
    required this.label,
    this.iconOnly = false,
  });
  final String value, label;
  final bool iconOnly;
  @override
  State<CopyControl> createState() => _CopyControlState();
}

class _CopyControlState extends State<CopyControl> {
  int attempt = 0;
  bool? copied;
  Timer? clear;
  @override
  void dispose() {
    clear?.cancel();
    super.dispose();
  }

  Future<void> copy() async {
    final token = ++attempt;
    final text = widget.value;
    var success = false;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      success = true;
    } catch (_) {
      success = false;
    }
    if (!mounted || attempt != token || text != widget.value) return;
    setState(() => copied = success);
    clear?.cancel();
    clear = Timer(const Duration(seconds: 2), () {
      if (mounted && token == attempt) setState(() => copied = null);
    });
  }

  @override
  void didUpdateWidget(CopyControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      attempt++;
      copied = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = copied == null
        ? widget.label
        : copied!
        ? 'Copied'
        : 'Copy failed. Retry';
    return Semantics(
      liveRegion: copied != null,
      label: label,
      button: true,
      onTap: copy,
      excludeSemantics: true,
      child: widget.iconOnly
          ? OrbitSwap(
              identity: label,
              child: action(
                copied == null
                    ? OrbitGlyph.copy
                    : copied!
                    ? OrbitGlyph.check
                    : OrbitGlyph.alert,
                label,
                copy,
                color: copied == null
                    ? null
                    : copied!
                    ? linkColor(context)
                    : Theme.of(context).colorScheme.error,
              ),
            )
          : TextButton(
              onPressed: copy,
              child: OrbitSwap(identity: label, child: Text(label)),
            ).responsive(),
    );
  }
}

class Results extends StatefulWidget {
  final Grid grid;
  final void Function(Cells)? edit;
  const Results(this.grid, {super.key, this.edit});
  @override
  State<Results> createState() => _ResultsState();
}

class _ResultsState extends State<Results> {
  Object? measurement;
  late List<double> widths;
  Grid get grid => widget.grid;
  void Function(Cells)? get edit => widget.edit;

  @override
  Widget build(BuildContext context) {
    final columns = grid.columns;
    return LayoutBuilder(
      builder: (c, box) {
        final key = (
          grid,
          box.maxWidth,
          MediaQuery.textScalerOf(c),
          Localizations.localeOf(c),
          Directionality.of(c),
          MediaQuery.boldTextOf(c),
        );
        if (measurement != key) {
          measurement = key;
          widths = OrbitGridGeometry.measure(c, box.maxWidth, [
            for (final (i, title) in columns.indexed)
              OrbitGridColumn(
                title,
                grid.rows.take(8).map((row) => display(row[i])),
              ),
          ]).widths;
        }
        Widget lineOf(Cells row, bool title) => Container(
          constraints: BoxConstraints(
            minHeight: title
                ? 36
                : edit == null
                ? 39
                : 48,
          ),
          decoration: BoxDecoration(
            color: title ? tint(c) : null,
            borderRadius: title ? BorderRadius.circular(11) : null,
            border: title ? null : Border(bottom: BorderSide(color: line(c))),
          ),
          child: Row(
            children: [
              for (final (i, v) in row.indexed)
                SizedBox(
                  width: widths[i],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    child: Text(
                      display(v),
                      textAlign:
                          grid.rows.any((r) => r[i] is num) &&
                              grid.rows.every(
                                (r) => r[i] == null || r[i] is num,
                              )
                          ? TextAlign.end
                          : TextAlign.start,
                      semanticsLabel: v == null
                          ? 'Database null'
                          : v == ''
                          ? 'Empty Text'
                          : v == 'NULL'
                          ? 'Text NULL'
                          : null,
                      style: title
                          ? mono.copyWith(fontSize: 13, color: muted(c))
                          : v == null
                          ? mono.copyWith(
                              fontStyle: FontStyle.italic,
                              color: dark(c)
                                  ? const Color(0xffcfadff)
                                  : const Color(0xff774aaa),
                            )
                          : const TextStyle(fontSize: 15),
                    ),
                  ),
                ),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectionArea(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    lineOf(columns, true),
                    for (final row in grid.rows)
                      edit == null
                          ? lineOf(row, false)
                          : OrbitInk(
                              onTap: () => edit!(row),
                              child: lineOf(row, false),
                            ),
                  ],
                ),
              ),
            ),
            if (grid.rows.isEmpty && !grid.more)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('No rows returned.'),
              ),
            if (grid.more)
              const Text('Preview truncated. Narrow the query to see more.'),
          ],
        );
      },
    );
  }
}

class OrbitMark extends StatelessWidget {
  const OrbitMark({super.key, this.size = 42});
  final double size;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/identity/${dark(context) ? "dark" : "light"}.png',
    width: size,
    height: size,
    excludeFromSemantics: true,
    filterQuality: FilterQuality.high,
  );
}

Color controlEdge(BuildContext c) => MediaQuery.highContrastOf(c)
    ? Theme.of(c).colorScheme.onSurface
    : dark(c)
    ? const Color(0xff829bb4)
    : const Color(0xff718397);

class DatabaseLabel extends StatelessWidget {
  const DatabaseLabel(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Database, $name',
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: linkColor(context).withValues(alpha: .08),
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OrbitIcon(OrbitGlyph.database, size: 18, color: linkColor(context)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: linkColor(context),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class DraftDot extends StatelessWidget {
  const DraftDot({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Draft',
    child: Container(
      margin: const EdgeInsetsDirectional.only(start: 8),
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: linkColor(context),
        shape: BoxShape.circle,
      ),
    ),
  );
}
