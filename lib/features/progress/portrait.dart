import 'dart:convert';
import '../../ui/orbit_controls.dart';
import 'package:flutter/material.dart';

import '../../ui/controls.dart';
import '../../ui/orbit_icons.dart';

class SettingsPortrait extends StatelessWidget {
  const SettingsPortrait({
    super.key,
    required this.photo,
    required this.label,
    required this.onTap,
  });
  final Widget photo;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final canvas = Theme.of(context).scaffoldBackgroundColor;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: OrbitInk(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            RepaintBoundary(
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: canvas,
                  border: Border.all(color: linkColor(context), width: 1.0),
                ),
                child: photo,
              ),
            ),
            Positioned(
              right: 1,
              bottom: 1,
              child: Container(
                width: 35,
                height: 35,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: panel(context),
                  border: Border.all(color: canvas, width: 3),
                ),
                child: Center(
                  child: OrbitIcon(
                    OrbitGlyph.camera,
                    color: Theme.of(context).colorScheme.onSurface,
                    size: 16,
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

/// The same illustration is used at both portrait sizes.
class PlanetAvatar extends StatelessWidget {
  const PlanetAvatar(this.radius, {super.key});
  final double radius;
  @override
  Widget build(BuildContext context) => ClipOval(
    child: ColoredBox(
      color: panel(context),
      child: OrbitMark(size: radius * 2),
    ),
  );
}

/// Decode off the presentation path. Until the next frame is ready, retain
/// the current provider, including when another request overtakes this one.
class ProfilePhoto extends StatefulWidget {
  const ProfilePhoto(this.radius, this.encoded, {super.key});
  final double radius;
  final String encoded;
  @override
  State<ProfilePhoto> createState() => _ProfilePhotoState();
}

class _ProfilePhotoState extends State<ProfilePhoto> {
  MemoryImage? current;
  int request = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (request == 0) resolve();
  }

  @override
  void didUpdateWidget(ProfilePhoto old) {
    super.didUpdateWidget(old);
    if (old.encoded != widget.encoded) resolve();
  }

  Future<void> resolve() async {
    final ticket = ++request;
    if (widget.encoded.isEmpty) {
      current = null;
      return;
    }
    try {
      final provider = MemoryImage(base64Decode(widget.encoded));
      bool failed = false;
      await precacheImage(provider, context, onError: (_, _) => failed = true);
      if (!failed && mounted && request == ticket) {
        setState(() => current = provider);
      }
    } on FormatException {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.radius * 2;
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: AnimatedSwitcher(
          duration: OrbitMotion.selection(context),
          // Keep the outgoing frame fully opaque underneath the incoming one.
          layoutBuilder: (front, previous) => Stack(
            fit: StackFit.expand,
            children: [if (previous.isNotEmpty) previous.last, ?front],
          ),
          transitionBuilder: (child, animation) => AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, child) => Opacity(
              opacity: animation.status == AnimationStatus.reverse
                  ? 1
                  : animation.value,
              child: child,
            ),
          ),
          child: current == null
              ? PlanetAvatar(widget.radius)
              : Image(
                  key: ObjectKey(current),
                  image: current!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
        ),
      ),
    );
  }
}
