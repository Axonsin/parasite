import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'wallpaper_controller.dart';

/// Page-only wallpaper: Navigator overlays keep their own Material backgrounds.
class WallpaperScaffold extends StatefulWidget {
  const WallpaperScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;

  @override
  State<WallpaperScaffold> createState() => _WallpaperScaffoldState();
}

class _WallpaperScaffoldState extends State<WallpaperScaffold> {
  String? _failedPath;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: wallpaperController,
    builder: (context, _) {
      final settings = wallpaperController.settings;
      final theme = Theme.of(context);
      final visible = settings.visible && settings.path != _failedPath;
      final pageTheme = visible
          ? theme.copyWith(
              scaffoldBackgroundColor: Colors.transparent,
              cardTheme: theme.cardTheme.copyWith(
                color: (theme.cardTheme.color ?? theme.cardColor).withValues(
                  alpha: 0.88,
                ),
                surfaceTintColor: Colors.transparent,
              ),
            )
          : theme;
      // Keep this structure stable when toggled, preserving page/scroll state.
      return ColoredBox(
        color: theme.scaffoldBackgroundColor,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (visible)
              Positioned.fill(
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: ClipRect(
                      child: RepaintBoundary(
                        child: Opacity(
                          opacity: settings.opacity,
                          child: ImageFiltered(
                            enabled: settings.blur > 0,
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: settings.blur,
                              sigmaY: settings.blur,
                              tileMode: TileMode.clamp,
                            ),
                            child: Image.file(
                              File(settings.path!),
                              key: ValueKey('wallpaper-image/${settings.path}'),
                              fit: BoxFit.cover,
                              alignment: Alignment.center,
                              errorBuilder: (context, error, stack) {
                                final path = settings.path;
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted && _failedPath != path) {
                                    setState(() => _failedPath = path);
                                  }
                                });
                                return const SizedBox.shrink();
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              key: const ValueKey('wallpaper-page'),
              child: Theme(
                data: pageTheme,
                child: Scaffold(
                  appBar: widget.appBar,
                  body: widget.body,
                  bottomNavigationBar: widget.bottomNavigationBar,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
