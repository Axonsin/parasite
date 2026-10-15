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
