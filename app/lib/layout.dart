import 'package:flutter/material.dart';

import 'theme.dart';

/// Window-size handling.
///
/// The tablet target (692dp wide) had room the phone layout wasted, but no page
/// ended up wanting a second scroll column — a parallel column splits things
/// that read as one chain (a card and the log it produced). What the extra width
/// buys instead is *density*: more tiles across a grid, more cards per row.
/// [LayoutBreakpoints.wide] is the switch those grids consult.

abstract final class LayoutBreakpoints {
  /// At or above this width, grid-like content lays out more items per row.
  ///
  /// 600 is Material 3's compact/medium boundary, and the only threshold that
  /// puts the tablet target (692dp) on the dense side. The tests' default
  /// 800-wide surface is also dense, which is what the widget tests exercise.
  static const double wide = 600;

  /// Content max width on very wide windows, so text lines stay readable.
  static const double maxContent = 1040;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wide;
}

/// True when the viewport is wide enough to spend extra width on density.
bool isWideLayout(BuildContext context) => LayoutBreakpoints.isWide(context);

/// Single-column page body with a consistent inset and a centered max-width cap.
///
/// Used for pages that stay one column at every width — the settings list, where
/// rows carry long option labels and a second 330dp column would only wrap them
/// badly.
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.child,
    this.maxWidth = LayoutBreakpoints.maxContent,
    this.padding,
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(Space.page),
        child: child,
      ),
    ),
  );
}

/// A scrolling page body that stays one column, capped and centered when wide.
class SingleColumnPage extends StatelessWidget {
  const SingleColumnPage({
    super.key,
    required this.children,
    this.pageKey,
    this.maxWidth = 720,
    this.padding = const EdgeInsets.all(Space.page),
    this.physics,
  });

  final List<Widget> children;
  final PageStorageKey<String>? pageKey;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  /// Passed through to the [ListView]. Pages that wrap this in a
  /// `RefreshIndicator` need [AlwaysScrollableScrollPhysics] so the pull
  /// gesture works even when the content happens to fit.
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: ListView(
        key: pageKey,
        padding: padding,
        physics: physics,
        children: [...children, const SizedBox(height: Space.pageBottom)],
      ),
    ),
  );
}

/// A single scrolling column, capped and centered when the window is wide.
///
/// This is the page shell for every page now. Two pages briefly used a
/// side-by-side variant; both turned out to read better as one column, so the
/// only thing that still varies between them is [maxWidth] — narrow enough to
/// keep text lines readable on the tablet, wide enough that [packIntoRows] can
/// still fit two tiles across.
class ResponsiveColumns extends StatelessWidget {
  const ResponsiveColumns({
    super.key,
    required this.left,
    this.right,
    this.pageKey,
    this.padding = const EdgeInsets.all(Space.page),
    this.leading,
    this.controller,
    this.maxWidth = 820,
  });

  final List<Widget> left;

  /// Appended after [left]. Kept so callers can express "these are the trailing
  /// items" without ordering confusion; there is no longer a second column.
  final List<Widget>? right;

  final PageStorageKey<String>? pageKey;
  final EdgeInsetsGeometry padding;

  /// Content pinned above the body (banners, page headers).
  final List<Widget>? leading;

  /// Attached to the scrolling viewport, so a caller that scrolls
  /// programmatically (the capture reveal) keeps working.
  final ScrollController? controller;

  /// Cap for the column. Wider than a pure reading measure because the capture
  /// timeline packs two tiles across inside it.
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: ListView(
        key: pageKey,
        controller: controller,
        padding: padding,
        children: [
          ...?leading,
          ...left,
          ...?right,
          const SizedBox(height: Space.pageBottom),
        ],
      ),
    ),
  );
}

/// Distributes [items] into rows of [columns], keeping source order.
///
/// Used instead of a lazy `GridView` for the capture timeline: the page scrolls
/// to a tile via a `GlobalKey` on its context, and tests assert on the tiles'
/// adjacency, so every tile has to stay built and in order.
List<Widget> packIntoRows(
  List<Widget> items, {
  required int columns,
  double gap = Space.md,
  double runGap = Space.md,
}) {
  if (columns <= 1 || items.length < 2) return items;
  final rows = <Widget>[];
  for (var i = 0; i < items.length; i += columns) {
    final slice = items.sublist(i, (i + columns).clamp(0, items.length));
    rows.add(
      Padding(
        padding: EdgeInsets.only(bottom: runGap),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < columns; c++) ...[
              if (c > 0) SizedBox(width: gap),
              Expanded(
                child: c < slice.length
                    ? slice[c]
                    // Keeps the last row's tiles at column width instead of
                    // stretching a lone trailing tile across the full row.
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ),
    );
  }
  return rows;
}
