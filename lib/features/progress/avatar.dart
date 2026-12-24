import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../ui/controls.dart';

class CropAvatar extends StatefulWidget {
  final ui.Image image;
  const CropAvatar(this.image, {super.key});
  @override
  State<CropAvatar> createState() => _CropAvatarState();
}

class _CropAvatarState extends State<CropAvatar> {
  final transform = TransformationController();
  bool saving = false, cropFailed = false;
  double previousSide = 0;
  @override
  void dispose() {
    widget.image.dispose();
    transform.dispose();
    super.dispose();
  }

  Future<void> save(double size, double scale) async {
    if (saving) return;
    saving = true;
    try {
      final top = transform.toScene(Offset.zero) / scale;
      final end = transform.toScene(Offset(size, size)) / scale;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        widget.image,
        Rect.fromPoints(top, end),
        const Rect.fromLTWH(0, 0, 320, 320),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(320, 320);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('Unable to encode image');
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        Navigator.pop<Uint8List>(context, data.buffer.asUint8List());
      }
    } catch (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        setState(() => cropFailed = true);
      }
    } finally {
      saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.image;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final side = math.min(
              360.0,
              math.min(box.maxWidth - 36, math.max(150.0, box.maxHeight - 245)),
            );
            final scale = side / math.min(image.width, image.height);
            if (previousSide != side) {
              final value = transform.value.clone();
              if (previousSide == 0) {
                value.setTranslationRaw(
                  (side - image.width * scale) / 2,
                  (side - image.height * scale) / 2,
                  0,
                );
              } else {
                final change = side / previousSide;
                value.setTranslationRaw(
                  value.storage[12] * change,
                  value.storage[13] * change,
                  0,
                );
              }
              previousSide = side;
              transform.value = value;
            }
            return Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Crop Photo', style: heading),
                    gap,
                    const Text('Drag to position and pinch to zoom.'),
                    gap,
                    SizedBox.square(
                      dimension: side,
                      child: ClipOval(
                        child: InteractiveViewer(
                          transformationController: transform,
                          constrained: false,
                          minScale: 1,
                          maxScale: 6,
                          child: RawImage(
                            image: image,
                            width: image.width * scale,
                            height: image.height * scale,
                          ),
                        ),
                      ),
                    ),
                    gap,
                    if (cropFailed)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          'Unable to crop this photo. Choose a smaller image.',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    Wrap(
                      spacing: 16,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ).responsive(),
                        primary('Save', () => save(side, scale)),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
