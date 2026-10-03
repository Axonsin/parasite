import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The same image participates in both ends of the thumbnail transition.
class CapturePreviewImage extends StatelessWidget {
  const CapturePreviewImage({super.key, required this.path, required this.tag});

  final String path;
  final Object tag;

  @override
  Widget build(BuildContext context) => Hero(
    tag: tag,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        File(path),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Center(
          child: Icon(Icons.broken_image_outlined, color: Colors.grey),
        ),
      ),
    ),
  );
}

void showCapturePreview(
  BuildContext context, {
  required String path,
  required Object tag,
  required String name,
}) {
  final reducedMotion = MediaQuery.disableAnimationsOf(context);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      barrierLabel: '关闭预览',
      transitionDuration: Duration(milliseconds: reducedMotion ? 0 : 320),
      reverseTransitionDuration: Duration(
        milliseconds: reducedMotion ? 0 : 240,
      ),
      pageBuilder: (context, animation, secondaryAnimation) {
        void close() => Navigator.of(context).pop();
        final fade = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
          child: Focus(
            autofocus: true,
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FadeTransition(
                    opacity: fade,
                    child: GestureDetector(
                      onTap: close,
                      excludeFromSemantics: true,
                      child: const DecoratedBox(
                        key: ValueKey('capture-preview-backdrop'),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xD91C1E23),
                              Color(0xEB08090C),
                              Color(0xF2121418),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 64, 16, 60),
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: CapturePreviewImage(path: path, tag: tag),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: FadeTransition(
                      opacity: fade,
                      child: Stack(
                        children: [
                          Positioned(
                            top: 8,
                            right: 12,
                            child: IconButton.filledTonal(
                              onPressed: close,
                              tooltip: '关闭预览',
                              style: IconButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor: const Color(0x663E4148),
                              ),
                              icon: const Icon(Icons.close),
                            ),
                          ),
                          Positioned(
                            left: 24,
                            right: 24,
                            bottom: 16,
                            child: Text(
                              name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFFD5D7DD),
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
