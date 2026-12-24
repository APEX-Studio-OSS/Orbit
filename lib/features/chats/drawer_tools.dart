import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../ui/controls.dart';
import '../../ui/orbit_controls.dart';
import '../../ui/orbit_icons.dart';

class OrbitDrawerTools extends StatefulWidget {
  const OrbitDrawerTools({
    super.key,
    required this.openDatabases,
    required this.onQuery,
    required this.onSearchMode,
  });
  final VoidCallback openDatabases;
  final ValueChanged<String> onQuery;
  final ValueChanged<bool> onSearchMode;
  @override
  State<OrbitDrawerTools> createState() => OrbitDrawerToolsState();
}

class OrbitDrawerToolsState extends State<OrbitDrawerTools>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.dismissed && !_active && mounted) {
        _text.clear();
        widget.onQuery('');
      }
    });
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _trigger = FocusNode();
  bool _active = false;
  int _focusTicket = 0;

  bool closeSearch({bool restoreFocus = true}) {
    if (!_active) return false;
    _toggle(false, restoreFocus: restoreFocus);
    return true;
  }

  void _clear() {
    _text.clear();
    widget.onQuery('');
    _focus.requestFocus();
  }

  void _toggle(bool active, {bool restoreFocus = true}) {
    if (active == _active) return;
    final ticket = ++_focusTicket;
    setState(() => _active = active);
    if (!active) {
      _focus.unfocus();
    }
    _motion.duration = OrbitMotion.search(context);
    if (active) {
      _motion.forward();
    } else {
      _motion.reverse();
    }
    widget.onSearchMode(active);
    if (!active && !restoreFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ticket != _focusTicket || _active != active) return;
      (active ? _focus : _trigger).requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (OrbitMotion.reduced(context) && _motion.isAnimating) {
      _motion.value = _active ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    _text.dispose();
    _focus.dispose();
    _trigger.dispose();
    super.dispose();
  }

  Widget _databases(double width, double scale) {
    final tight = width < 70 + scale * 5.3;
    final label = Text(
      'Databases',
      textAlign: TextAlign.center,
      style: strong.copyWith(fontSize: 15, color: actionInk),
    );
    final icon = const OrbitIcon(
      OrbitGlyph.database,
      color: actionInk,
      size: 20,
    );
    return Material(
      color: actionColor(context),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: OrbitInk(
        onTap: widget.openDatabases,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tight ? 6 : 14,
              vertical: 6,
            ),
            child: tight
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [icon, label],
                  )
                : Row(
                    children: [
                      icon,
                      const SizedBox(width: 8),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: label,
                        ),
                      ),
                      RotatedBox(
                        quarterTurns:
                            Directionality.of(context) == TextDirection.rtl
                            ? 1
                            : 3,
                        child: const OrbitIcon(
                          OrbitGlyph.down,
                          color: actionInk,
                          size: 17,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _search(double width) => Material(
    color: tint(context),
    shape: const StadiumBorder(),
    clipBehavior: Clip.antiAlias,
    child: Row(
      children: [
        const SizedBox(width: 44),
        Expanded(
          child: Semantics(
            label: 'Search Chats',
            child: TextField(
              selectAllOnFocus: false,
              enableIMEPersonalizedLearning: false,
              enableSuggestions: false,
              autocorrect: false,
              smartQuotesType: SmartQuotesType.disabled,
              smartDashesType: SmartDashesType.disabled,
              controller: _text,
              focusNode: _focus,
              textInputAction: TextInputAction.search,

              onChanged: widget.onQuery,
              onSubmitted: (_) => _focus.unfocus(),
              decoration: const InputDecoration(
                hintText: 'Search Chats',
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _text,
          builder: (_, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : action(OrbitGlyph.close, 'Clear Search', _clear),
        ),
        action(OrbitGlyph.back, 'Close Search', closeSearch),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(15);
    return CallbackShortcuts(
      bindings: {
        if (_active)
          const SingleActivator(LogicalKeyboardKey.escape): closeSearch,
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return AnimatedBuilder(
            animation: _motion,
            builder: (context, child) {
              final t = OrbitMotion.ease.transform(_motion.value);
              final fade = ((t - .27) / .73).clamp(0.0, 1.0);
              return Stack(
                children: [
                  ExcludeFocus(
                    excluding: _active,
                    child: ExcludeSemantics(
                      excluding: _active,
                      child: IgnorePointer(
                        ignoring: _active,
                        child: Row(
                          children: [
                            Expanded(
                              child: Opacity(
                                opacity: 1 - t,
                                child: _databases(width - 58, scale),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox.square(
                              dimension: 48,
                              child: Opacity(
                                opacity: 1 - t,
                                child: IconButton(
                                  focusNode: _trigger,
                                  tooltip: 'Search Chats',
                                  onPressed: () => _toggle(true),
                                  style: IconButton.styleFrom(
                                    backgroundColor: tint(context),
                                  ),
                                  icon: const OrbitIcon(
                                    OrbitGlyph.search,
                                    size: 21,
                                  ),
                                ).responsive(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    end: 0,
                    top: 0,
                    bottom: 0,
                    width: 48 + (width - 48) * t,
                    child: IgnorePointer(
                      ignoring: !_active,
                      child: ExcludeFocus(
                        excluding: !_active,
                        child: ExcludeSemantics(
                          excluding: !_active,
                          child: Center(
                            child: _motion.isDismissed && !_active
                                ? const SizedBox.shrink()
                                : Container(
                                    height: scale * 1.5 + 27,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: ShapeDecoration(
                                      color: tint(context),
                                      shape: const StadiumBorder(),
                                    ),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (_active || _motion.value > 0)
                                          OverflowBox(
                                            alignment: AlignmentDirectional
                                                .centerStart,
                                            minWidth: width,
                                            maxWidth: width,
                                            child: Opacity(
                                              opacity: fade,
                                              child: child,
                                            ),
                                          ),
                                        const PositionedDirectional(
                                          start: 0,
                                          top: 0,
                                          bottom: 0,
                                          width: 44,
                                          child: Center(
                                            child: OrbitIcon(
                                              OrbitGlyph.search,
                                              size: 21,
                                            ),
                                          ),
                                        ),
                                      ],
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
            child: _search(width),
          );
        },
      ),
    );
  }
}
