import 'package:material_ui/material_ui.dart';

/// Something to say where content would be: nothing here yet, a problem,
/// or a thing to set up.
class Message extends StatelessWidget {
  const Message({
    super.key,
    this.icon,
    this.art,
    required this.title,
    this.body,
    this.action,
    this.secondary,
  });

  final IconData? icon;

  /// Shown in place of [icon], such as the [Prints].
  final Widget? art;
  final String title;
  final String? body;

  /// The one thing to do about it, usually a [FilledButton].
  final Widget? action;

  /// A lesser choice below [action].
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (art != null) ...[
          art!,
          const SizedBox(height: 24),
        ] else if (icon != null) ...[
          Icon(icon, size: 56, color: quiet),
          const SizedBox(height: 16),
        ],
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        if (body != null) ...[
          const SizedBox(height: 8),
          Text(
            body!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: quiet),
          ),
        ],
        if (action != null) ...[const SizedBox(height: 24), action!],
        if (secondary != null) ...[const SizedBox(height: 8), secondary!],
      ],
    );
  }
}

/// A [Message] in the middle of an otherwise empty screen. Scrolls when
/// it does not fit.
class MessagePage extends StatelessWidget {
  const MessagePage({super.key, required this.message});

  final Message message;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: message,
      ),
    ),
  );
}
