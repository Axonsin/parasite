import 'dart:async';

import 'package:flutter/material.dart';

import 'theme.dart';

/// Reusable animation primitives.
///
/// Two rules hold for everything in this file, because the pages rebuild on a
/// 1-second poll and the widget tests drive them with `pumpAndSettle`:
///
///  1. An entrance animates **once**. It never replays because a parent
///     `ChangeNotifier` fired; a replaying entrance both looks broken and makes
///     `pumpAndSettle` hang.
///  2. Everything collapses to `Duration.zero` under
///     `MediaQuery.disableAnimationsOf`. This is the same accessibility contract
///     the capture preview and activity picker already follow.

// ---------------------------------------------------------------- entrance

/// Fades and lifts its child into place once, on first build.
///
/// [index] staggers siblings; [Motion.delayFor] clamps the ramp so a long list
/// does not turn into a multi-second entrance.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.offset = 12,
  });

  final Widget child;
  final int index;

  /// Vertical travel in logical pixels.
  final double offset;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.base,
  );

  /// Never rebuilt: the entrance must not restart when the parent notifies.
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Motion.standard,
  );

  bool _started = false;
  Timer? _delay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final delay = Motion.delayFor(context, widget.index);
    if (delay == Duration.zero) {
      _controller.value = 1;
      return;
    }
    // A real Timer, not Future.delayed: the list can scroll the child away, or
    // tear the whole page down, before the delay elapses. A future would keep
    // running against a disposed controller and leave the widget tests with a
    // pending-timer failure.
    _delay = Timer(delay, () {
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
  Widget build(BuildContext context) {
    if (Motion.resolve(context, Motion.base) == Duration.zero) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(
          offset: Offset(0, widget.offset * (1 - _curve.value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// Wraps a list of children so each one enters in sequence.
List<Widget> staggered(BuildContext context, List<Widget> children) => [
  for (var i = 0; i < children.length; i++)
    StaggeredEntrance(
      key: children[i].key == null
          ? null
          : ValueKey('stagger/${children[i].key}'),
      index: i,
      child: children[i],
    ),
];

// ---------------------------------------------------------------- badge

/// A pill badge whose color eases and whose content cross-fades.
///
/// Used for the arm/disarm state, where the old build swapped colors instantly.
class AnimatedStatusBadge extends StatefulWidget {
  const AnimatedStatusBadge({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    this.leading,
    this.compact = false,
  });

  final String label;
  final Color background;
  final Color foreground;
  final Widget? leading;
  final bool compact;

  @override
  State<AnimatedStatusBadge> createState() => _AnimatedStatusBadgeState();
}

class _AnimatedStatusBadgeState extends State<AnimatedStatusBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: Motion.slow,
  );

  @override
  void didUpdateWidget(AnimatedStatusBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Re-enter the badge only when the *state* changed, not on every rebuild:
    // the page rebuilds once a second off the polling timer.
    if (oldWidget.label != widget.label) {
      _pop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween<double>(begin: 1, end: 1.08), weight: 40),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.08,
          end: 1,
        ).chain(CurveTween(curve: Motion.overshoot)),
        weight: 60,
      ),
    ]).animate(_pop);

    final animationDuration = Motion.resolve(context, Motion.base);
    final body = TweenAnimationBuilder<Color?>(
      duration: animationDuration,
      curve: Motion.standard,
      tween: ColorTween(end: widget.background),
      builder: (context, background, _) => Container(
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? Space.sm : 10,
          vertical: widget.compact ? 3 : 5,
        ),
        decoration: BoxDecoration(
          color: background ?? widget.background,
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.leading != null) ...[
              widget.leading!,
              const SizedBox(width: 6),
            ],
            DefaultTextStyle(
              style: TextStyle(
                color: widget.foreground,
                fontWeight: FontWeight.w600,
                fontSize: widget.compact ? 12 : 13,
              ),
              child: AnimatedSwitcher(
                duration: Motion.resolve(context, Motion.fast),
                child: Text(widget.label, key: ValueKey(widget.label)),
              ),
            ),
          ],
        ),
      ),
    );

    if (Motion.resolve(context, Motion.slow) == Duration.zero) return body;
    return ScaleTransition(scale: scale, child: body);
  }
}

// ---------------------------------------------------------------- swap

/// Cross-fades and nudge-slides text when its value changes.
class CountSwapText extends StatelessWidget {
  const CountSwapText(this.text, {super.key, this.style, this.textAlign});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final duration = Motion.resolve(context, Motion.base);
    if (duration == Duration.zero) {
      return Text(text, style: style, textAlign: textAlign);
    }
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Motion.standard,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.12),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, ?current],
      ),
      child: Text(
        text,
        key: ValueKey(text),
        style: style,
        textAlign: textAlign,
      ),
    );
  }
}

// ---------------------------------------------------------------- accordion

/// A collapsible section with a rotating chevron and an animated body.
///
/// Deliberately not an [ExpansionTile]: the About page's tiles are found by type
/// in tests, so those stay as they are. This is for the control page's panels.
class SectionAccordion extends StatefulWidget {
  const SectionAccordion({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.icon,
    this.initiallyExpanded = false,
    this.trailing,
    this.onExpansionChanged,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final List<Widget> children;
  final bool initiallyExpanded;
  final Widget? trailing;

  /// Fires when the open state flips. Callers whose body is expensive use it to
  /// build the body lazily on first expansion.
  final ValueChanged<bool>? onExpansionChanged;

  @override
  State<SectionAccordion> createState() => SectionAccordionState();
}

class SectionAccordionState extends State<SectionAccordion> {
  late bool _open = widget.initiallyExpanded;

  void _toggle() {
    setState(() => _open = !_open);
    widget.onExpansionChanged?.call(_open);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: Radii.cardBorder,
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.md,
                Space.md,
                Space.md,
              ),
              child: Row(
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 20, color: scheme.onSurfaceVariant),
                    const SizedBox(width: Space.md),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title, style: theme.textTheme.titleMedium),
                        if (widget.subtitle != null)
                          Text(
                            widget.subtitle!,
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  if (widget.trailing != null) widget.trailing!,
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: Motion.resolve(context, Motion.base),
                    curve: Motion.standard,
                    child: Icon(
                      Icons.expand_more,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: Motion.resolve(context, Motion.base),
            curve: Motion.standard,
            alignment: Alignment.topCenter,
            // Offstage rather than swapping the children out: the collapsed body
            // stays mounted, which is what the ExpansionTile this replaced did
            // with maintainState. Dropping it would dispose stateful bodies (the
            // log panel's stream and its line buffer) every time the section is
            // folded.
            child: Offstage(
              offstage: !_open,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.children,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- progress

/// A progress bar that eases between values instead of snapping.
class AnimatedProgressBar extends StatelessWidget {
  const AnimatedProgressBar({super.key, this.value, this.minHeight = 4});

  /// Null renders an indeterminate bar.
  final double? value;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    // An indeterminate bar has nothing to animate, and a null `end` trips
    // TweenAnimationBuilder's assertion, so it skips the tween entirely.
    if (value == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(Radii.pill),
        child: LinearProgressIndicator(minHeight: minHeight),
      );
    }
    return TweenAnimationBuilder<double>(
      duration: Motion.resolve(context, Motion.base),
      curve: Motion.standard,
      tween: Tween(end: value),
      builder: (context, animated, _) => ClipRRect(
        borderRadius: BorderRadius.circular(Radii.pill),
        child: LinearProgressIndicator(value: animated, minHeight: minHeight),
      ),
    );
  }
}

// ---------------------------------------------------------------- tabs

/// Keeps every top-level tab mounted while sliding between pages.
///
/// PageView retains scroll offsets, drafts, logs and the captures GlobalKey
/// without mounting a second copy during a transition. Horizontal drags are
/// disabled so a vertical pull-to-refresh never changes tabs accidentally.
class AnimatedTabStack extends StatefulWidget {
  const AnimatedTabStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = Motion.base,
  });

  final int index;
  final List<Widget> children;
  final Duration duration;

  @override
  State<AnimatedTabStack> createState() => AnimatedTabStackState();
}

class AnimatedTabStackState extends State<AnimatedTabStack> {
  late final PageController _pageController = PageController(
    initialPage: widget.index,
  );
  late int _index = widget.index;

  @override
  void didUpdateWidget(AnimatedTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    _index = widget.index;
    if (!_controllerIsReady) return;
    if (Motion.resolve(context, widget.duration) == Duration.zero) {
      _pageController.jumpToPage(_index);
    } else {
      unawaited(
        _pageController.animateToPage(
          _index,
          duration: widget.duration,
          curve: Motion.emphasized,
        ),
      );
    }
  }

  bool get _controllerIsReady =>
      _pageController.hasClients && _pageController.position.haveDimensions;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Motion.resolve(context, widget.duration) == Duration.zero) {
      if (_controllerIsReady) _pageController.jumpToPage(_index);
      return IndexedStack(index: _index, children: widget.children);
    }
    return PageView(
      controller: _pageController,
      physics: const NeverScrollableScrollPhysics(),
      children: widget.children,
    );
  }
}

// ---------------------------------------------------------------- route

/// Shared-axis style page transition: the incoming page slides a little and
/// fades. Used for the About route, which previously used the default platform
/// transition.
class SharedAxisRoute<T> extends PageRouteBuilder<T> {
  SharedAxisRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (context, _, _) => builder(context),
        transitionsBuilder: (context, animation, secondary, child) {
          final duration = Motion.resolve(context, Motion.slow);
          if (duration == Duration.zero) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: Motion.emphasized,
            reverseCurve: Curves.easeIn,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.06, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      );
}

// ---------------------------------------------------------------- marquee

/// A single-line label that scrolls to its end and back when it does not fit.
///
/// The capture tiles share their bottom row between the timestamp, the owning
/// app's name and the row actions, so a long game name has to travel instead of
/// ellipsizing into uselessness. Fits → plain text. Overflows → hold, travel to
/// the end, hold, travel home, repeat. Under reduce-motion, or when the text
/// fits, nothing loops, so this keeps this file's pumpAndSettle contract unless
/// a test deliberately builds an overflowing label with animations enabled —
/// such a test must step time with `pump(duration)` instead.
class MarqueeText extends StatefulWidget {
  const MarqueeText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle? style;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  static const _hold = Duration(seconds: 2);

  late final AnimationController _travel = AnimationController(
    vsync: this,
    duration: Motion.slow,
  );
  Timer? _timer;
  bool _running = false;

  @override
  void dispose() {
    _timer?.cancel();
    _travel.dispose();
    super.dispose();
  }

  /// Measured by the builder below; the cycle reads it to pace the travel.
  double _overflow = 0;

  void _startCycle() {
    _running = true;
    _timer = Timer(_hold, _toEnd);
  }

  void _toEnd() {
    if (!mounted) return;
    _travel.duration = Duration(
      milliseconds: (_overflow * 18).clamp(300, 1200).toInt(),
    );
    _travel.forward().whenComplete(() {
      if (!mounted) return;
      _timer = Timer(_hold, _toHome);
    });
  }

  void _toHome() {
    if (!mounted) return;
    _travel.reverse().whenComplete(() {
      if (!mounted) return;
      _timer = Timer(_hold, _toEnd);
    });
  }

  /// Deferred to a post-frame callback: stopping the controller mid-build would
  /// notify the AnimatedBuilder while the tree is locked.
  void _stopSoon() {
    _running = false;
    _timer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _travel
        ..stop()
        ..value = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(
        widget.text,
        style: widget.style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Measure with the same scaler the rendered Text below inherits, or
        // enlarged accessibility text would clip vertically and scroll short
        // of its tail.
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final natural = painter.width;
        final lineHeight = painter.height;
        final fits = natural <= constraints.maxWidth;
        painter.dispose();
        if (fits) {
          if (_running) _stopSoon();
          return Text(
            widget.text,
            style: widget.style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }
        _overflow = natural - constraints.maxWidth;
        if (!_running) _startCycle();
        // The fixed line height is load-bearing: this widget sits in scroll
        // lists whose vertical constraints are unbounded, and an OverflowBox
        // without a maxHeight would size itself to constraints.biggest —
        // infinity — silently exploding the list's scroll extent in release
        // builds, where the layout assert never runs.
        return SizedBox(
          width: constraints.maxWidth,
          height: lineHeight,
          child: ClipRect(
            child: AnimatedBuilder(
              animation: _travel,
              builder: (context, child) => Transform.translate(
                offset: Offset(-_overflow * _travel.value, 0),
                child: child,
              ),
              // OverflowBox is what relaxes the width: an Align would still
              // hand the Text a bounded maxWidth, the paragraph would clip at
              // layout time, and no translation could reveal the tail.
              child: OverflowBox(
                maxWidth: double.infinity,
                maxHeight: lineHeight,
                alignment: Alignment.centerLeft,
                child: Text(widget.text, style: widget.style, maxLines: 1),
              ),
            ),
          ),
        );
      },
    );
  }
}
