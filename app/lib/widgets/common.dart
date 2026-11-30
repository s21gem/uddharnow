import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/icons.dart';
import '../core/labels.dart';
import '../core/providers.dart';
import '../core/theme.dart';

class Motion {
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 260);
  static const slow = Duration(milliseconds: 420);
  static const ease = Curves.easeOutCubic;

  /// True when the user asked the system to reduce motion.
  static bool reduced(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// Fades and lifts a child into place; [index] staggers items in a list.
class Enter extends StatelessWidget {
  final Widget child;
  final int index;
  final double offset;
  const Enter({super.key, required this.child, this.index = 0, this.offset = 0.06});

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    return child
        .animate(delay: Duration(milliseconds: 35 * index.clamp(0, 12)))
        .fadeIn(duration: Motion.base, curve: Motion.ease)
        .slideY(begin: offset, end: 0, duration: Motion.base, curve: Motion.ease);
  }
}

/// Shrinks a little while pressed.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius radius;
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.radius = const BorderRadius.all(Radius.circular(AppSpace.radius)),
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.975 : 1,
        duration: Motion.fast,
        curve: Motion.ease,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(onTap: widget.onTap, borderRadius: widget.radius, child: widget.child),
        ),
      ),
    );
  }
}

class SurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.color,
    this.borderColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? scheme.surface,
        borderRadius: BorderRadius.circular(AppSpace.radius),
        border: Border.all(color: borderColor ?? scheme.outline),
      ),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}

/// Small uppercase label above a group of content.
class Eyebrow extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const Eyebrow(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 1.1),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A big number with a short label, e.g. ETA or a count.
class Figure extends StatelessWidget {
  final String value;
  final String label;
  final Color? color;
  final double size;
  const Figure(this.value, this.label, {super.key, this.color, this.size = 30});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: AppType.figure(size, color: color ?? scheme.onSurface)),
        const SizedBox(height: 2),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class IconDisc extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final bool solid;
  const IconDisc(this.icon, this.color, {super.key, this.size = 40, this.solid = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, size: size * 0.5, color: solid ? Colors.white : color),
    );
  }
}

class AppBadge extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  final bool solid;
  const AppBadge(this.text, this.color, {super.key, this.icon, this.solid = false});

  @override
  Widget build(BuildContext context) {
    final fg = solid ? Colors.white : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 5)],
          Text(
            text,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg, height: 1.1),
          ),
        ],
      ),
    );
  }
}

class PriorityBadge extends StatelessWidget {
  final String? priority;
  final bool solid;
  const PriorityBadge(this.priority, {super.key, this.solid = false});
  @override
  Widget build(BuildContext context) =>
      AppBadge(label(priority ?? 'PENDING'), AppColors.priority(priority), icon: Ic.flag, solid: solid);
}

class StatusBadge extends StatelessWidget {
  final String status;
  const StatusBadge(this.status, {super.key});
  @override
  Widget build(BuildContext context) => AppBadge(label(status), AppColors.status(status));
}

/// Live-feed indicator: a breathing dot when connected.
class LiveDot extends ConsumerWidget {
  final bool compact;
  const LiveDot({super.key, this.compact = false});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(liveFeedProvider);
    return ValueListenableBuilder<bool>(
      valueListenable: feed.connected,
      builder: (context, connected, _) {
        final color = connected ? AppColors.safe : Theme.of(context).colorScheme.onSurfaceVariant;
        Widget dot = Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        );
        if (connected && !Motion.reduced(context)) {
          dot = dot.animate(onPlay: (c) => c.repeat(reverse: true)).fade(begin: 1, end: 0.35, duration: 1100.ms);
        }
        return Tooltip(
          message: connected ? 'Live updates on' : 'Reconnecting to live updates',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                dot,
                if (!compact) ...[
                  const SizedBox(width: 6),
                  Text(
                    connected ? 'Live' : 'Offline',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class Skeleton extends StatelessWidget {
  final double height;
  final double? width;
  final double radius;
  const Skeleton({super.key, this.height = 16, this.width, this.radius = 8});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHigh;
    final box = Container(
      height: height,
      width: width,
      decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(radius)),
    );
    if (Motion.reduced(context)) return box;
    return box
        .animate(onPlay: (c) => c.repeat())
        .shimmer(duration: 1200.ms, color: Colors.white.withValues(alpha: 0.35));
  }
}

class SkeletonList extends StatelessWidget {
  final int rows;
  const SkeletonList({super.key, this.rows = 4});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < rows; i++)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Skeleton(height: 44, width: 44, radius: 14),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Skeleton(height: 14, width: 180), SizedBox(height: 8), Skeleton(height: 12, width: 110)],
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconDisc(icon, scheme.onSurfaceVariant, size: 56),
            const SizedBox(height: AppSpace.lg),
            Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[const SizedBox(height: AppSpace.lg), action!],
          ],
        ),
      ),
    );
  }
}

/// Loading / error / data for an AsyncValue.
class AsyncBody<T> extends StatelessWidget {
  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  final Widget? loading;
  const AsyncBody(this.value, this.builder, {super.key, this.onRetry, this.loading});

  @override
  Widget build(BuildContext context) {
    return switch (value) {
      AsyncData(:final value) => builder(value),
      AsyncError(:final error) => EmptyState(
        icon: Ic.offline,
        title: 'Could not load this',
        message: '$error',
        action: onRetry == null
            ? null
            : OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Ic.refresh, size: 18),
                label: const Text('Try again'),
              ),
      ),
      _ => loading ?? const Padding(padding: EdgeInsets.all(AppSpace.lg), child: SkeletonList()),
    };
  }
}

class SlideToConfirm extends StatefulWidget {
  final String label;
  final Color color;
  final IconData icon;
  final Future<void> Function() onConfirmed;
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.color,
    required this.icon,
    required this.onConfirmed,
  });

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm> {
  double _drag = 0;
  bool _busy = false;
  static const _knob = 56.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, size) {
        final travel = size.maxWidth - _knob - 8;
        final progress = travel <= 0 ? 0.0 : (_drag / travel).clamp(0.0, 1.0);
        return Container(
          height: _knob + 8,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Positioned.fill(
                child: Center(
                  child: Opacity(
                    opacity: 1 - progress,
                    child: Text(
                      widget.label,
                      style: TextStyle(fontWeight: FontWeight.w700, color: widget.color, fontSize: 15.5),
                    ),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: _drag == 0 ? Motion.base : Duration.zero,
                curve: Motion.ease,
                left: 4 + _drag.clamp(0, travel),
                child: GestureDetector(
                  onHorizontalDragUpdate: _busy
                      ? null
                      : (d) => setState(() => _drag = (_drag + d.delta.dx).clamp(0, travel)),
                  onHorizontalDragEnd: _busy
                      ? null
                      : (_) async {
                          if (progress > 0.86) {
                            setState(() {
                              _drag = travel;
                              _busy = true;
                            });
                            try {
                              await widget.onConfirmed();
                            } finally {
                              if (mounted) {
                                setState(() {
                                  _busy = false;
                                  _drag = 0;
                                });
                              }
                            }
                          } else {
                            setState(() => _drag = 0);
                          }
                        },
                  child: Container(
                    width: _knob,
                    height: _knob,
                    decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
                    child: _busy
                        ? const Padding(
                            padding: EdgeInsets.all(18),
                            child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                          )
                        : Icon(widget.icon, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

void showMessage(BuildContext context, Object message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(error ? Ic.warning : Ic.check, color: error ? AppColors.rescue : AppColors.safe, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text('$message')),
          ],
        ),
      ),
    );
}

/// Runs an action, shows its error as a snackbar, returns true on success.
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (context.mounted && success != null) showMessage(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showMessage(context, e, error: true);
    return false;
  }
}

Future<String?> askText(
  BuildContext context,
  String title, {
  String hint = '',
  int minLength = 1,
  String action = 'Save',
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (controller.text.trim().length >= minLength) Navigator.pop(context, controller.text.trim());
          },
          child: Text(action),
        ),
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title, {
  String? message,
  String action = 'Confirm',
  bool danger = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: AppColors.rescue) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}
