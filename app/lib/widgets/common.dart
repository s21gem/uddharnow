import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/labels.dart';
import '../core/providers.dart';
import '../core/theme.dart';

/// Coloured chip with a text label (colour is never the only signal).
class AppBadge extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const AppBadge(this.text, this.color, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
        Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
      ]),
    );
  }
}

class PriorityBadge extends StatelessWidget {
  final String? priority;
  const PriorityBadge(this.priority, {super.key});
  @override
  Widget build(BuildContext context) =>
      AppBadge(label(priority ?? 'PENDING'), AppColors.priority(priority), icon: Icons.flag);
}

class StatusBadge extends StatelessWidget {
  final String status;
  const StatusBadge(this.status, {super.key});
  @override
  Widget build(BuildContext context) => AppBadge(label(status), AppColors.status(status));
}

/// Green or grey dot showing whether the live feed is connected.
class LiveDot extends ConsumerWidget {
  const LiveDot({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(liveFeedProvider);
    return ValueListenableBuilder<bool>(
      valueListenable: feed.connected,
      builder: (context, connected, _) => Tooltip(
        message: connected ? 'Live updates on' : 'Reconnecting...',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.circle, size: 10, color: connected ? AppColors.clear : Colors.grey),
            const SizedBox(width: 6),
            Text(connected ? 'Live' : 'Offline', style: const TextStyle(fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}

/// Loading / error / data for an AsyncValue, with a retry button on errors.
class AsyncBody<T> extends StatelessWidget {
  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  const AsyncBody(this.value, this.builder, {super.key, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return switch (value) {
      AsyncData(:final value) => builder(value),
      AsyncError(:final error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off, size: 40),
              const SizedBox(height: 8),
              Text('$error', textAlign: TextAlign.center),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
              ],
            ]),
          ),
        ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

void showMessage(BuildContext context, Object message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text('$message'),
      backgroundColor: error ? AppColors.critical : null,
    ));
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

Future<String?> askText(BuildContext context, String title, {String hint = '', int minLength = 1}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, autofocus: true, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (controller.text.trim().length >= minLength) Navigator.pop(context, controller.text.trim());
          },
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
