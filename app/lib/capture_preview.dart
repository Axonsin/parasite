import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'l10n/app_localizations.dart';
import 'theme.dart';

/// The same image participates in both ends of the thumbnail transition.
class CapturePreviewImage extends StatelessWidget {
  const CapturePreviewImage({super.key, required this.path, required this.tag});

  final String path;
  final Object tag;

  @override
  Widget build(BuildContext context) => Hero(
    tag: tag,
    child: ClipRRect(
      borderRadius: Radii.thumbBorder,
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

/// Fades its child in once, [delay] after the first build.
///
/// The overlay chrome used to appear with the route fade, which put the close
/// button on screen while the image was still scaling in. Under reduced motion
/// the controller starts at 1, so the chrome is simply there — no timer is
/// scheduled either way.
class _DelayedFade extends StatefulWidget {
  const _DelayedFade({required this.child});

  final Widget child;

  @override
  State<_DelayedFade> createState() => _DelayedFadeState();
}

class _DelayedFadeState extends State<_DelayedFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.base,
  );
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    // The controller cannot read the reduce-motion flag from a field
    // initializer, so the decision is made here instead.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    // A cancellable Timer, not Future.delayed: the overlay is often dismissed
    // before the delay elapses, and a leftover future would both forward a
    // disposed controller and trip the widget tests' pending-timer check.
    _delay = Timer(Motion.chromeDelay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: CurvedAnimation(parent: _controller, curve: Motion.standard),
    child: widget.child,
  );
}

void showCapturePreview(
  BuildContext context, {
  required String path,
  required Object tag,
  required String name,
}) {
  final l10n = AppLocalizations.of(context);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      barrierLabel: l10n.appClosePreview,
      transitionDuration: Motion.resolve(context, Motion.slow),
      reverseTransitionDuration: Motion.resolve(context, Motion.base),
      pageBuilder: (context, animation, secondaryAnimation) {
        void close() => Navigator.of(context).pop();
        final fade = CurvedAnimation(
          parent: animation,
          curve: Motion.standard,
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
                      child: DecoratedBox(
                        key: const ValueKey('capture-preview-backdrop'),
                        decoration: overlayBackdrop(),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.lg,
                        64,
                        Space.lg,
                        60,
                      ),
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: CapturePreviewImage(path: path, tag: tag),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: FadeTransition(
                      opacity: fade,
                      child: _DelayedFade(
                        child: Stack(
                          children: [
                            Positioned(
                              top: Space.sm,
                              right: Space.md,
                              child: IconButton.filledTonal(
                                onPressed: close,
                                tooltip: l10n.appClosePreview,
                                style: IconButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  backgroundColor: const Color(0x663E4148),
                                ),
                                icon: const Icon(Icons.close),
                              ),
                            ),
                            Positioned(
                              left: Space.xl,
                              right: Space.xl,
                              bottom: Space.lg,
                              child: Builder(
                                builder: (context) => Text(
                                  name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.bodySmall?.copyWith(
                                    color: overlayForeground,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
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
