import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/tokens.dart';
import '../errors/app_exception.dart';

class OmniCard extends StatelessWidget {
  const OmniCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(20), this.accentBar});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? accentBar; // 3px left priority bar (timetable slots)
  @override
  Widget build(BuildContext context) {
    final row = Row(crossAxisAlignment: accentBar != null ? CrossAxisAlignment.stretch : CrossAxisAlignment.center, children: [
      if (accentBar != null) Container(width: 3, color: accentBar),
      Expanded(child: Padding(padding: padding, child: child)),
    ]);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: accentBar != null ? IntrinsicHeight(child: row) : row),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.label, {super.key, this.color = OmniColors.tertiary});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(OmniRadius.sm)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label.toUpperCase(),
              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.66)),
        ]),
      );
}

/// Demo tenants are always labelled so demo data is never mistaken for live data.
class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key});
  @override
  Widget build(BuildContext context) => const StatusPill('Demo data', color: OmniColors.warning);
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: OmniSpace.lg, bottom: OmniSpace.sm),
        child: Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Honest "not available" state for features that need hardware, credentials or institutional approval.
class UnavailableCard extends StatelessWidget {
  const UnavailableCard({super.key, required this.title, required this.requirement, this.icon = Icons.lock_clock});
  final String title;
  final String requirement;
  final IconData icon;
  @override
  Widget build(BuildContext context) => OmniCard(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: OmniColors.outline),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600))), const SizedBox(width: 8), const StatusPill('Not active', color: OmniColors.outline)]),
              const SizedBox(height: 4),
              Text(requirement, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: OmniColors.onSurfaceVariant)),
            ]),
          ),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, this.message, this.icon = Icons.inbox_outlined, this.action});
  final String title;
  final String? message;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 36, color: OmniColors.outline),
            const SizedBox(height: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600), textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 4),
              Text(message!, textAlign: TextAlign.center, style: const TextStyle(color: OmniColors.onSurfaceVariant)),
            ],
            if (action != null) ...[const SizedBox(height: 12), action!],
          ]),
        ),
      );
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final e = AppException.from(error);
    return EmptyState(
      icon: Icons.cloud_off,
      title: e.message,
      action: (onRetry != null && e.retryable) ? OutlinedButton(onPressed: onRetry, child: const Text('Retry')) : null,
    );
  }
}

class LoadingBlock extends StatelessWidget {
  const LoadingBlock({super.key, this.height = 72});
  final double height;
  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(color: OmniColors.surfaceContainer, borderRadius: BorderRadius.circular(OmniRadius.lg)),
      );
}

/// One place that renders the loading / error / empty / data states for a provider.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({
    super.key,
    required this.value,
    required this.builder,
    this.onRetry,
    this.isEmpty,
    this.emptyTitle = 'Nothing here yet',
    this.emptyMessage,
    this.loadingHeight = 72,
  });
  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  final bool Function(T data)? isEmpty;
  final String emptyTitle;
  final String? emptyMessage;
  final double loadingHeight;
  @override
  Widget build(BuildContext context) => value.when(
        loading: () => LoadingBlock(height: loadingHeight),
        error: (e, _) => ErrorState(error: e, onRetry: onRetry),
        data: (d) => (isEmpty?.call(d) ?? false) ? EmptyState(title: emptyTitle, message: emptyMessage) : builder(d),
      );
}

/// Button that ignores re-taps while its async action runs (prevents duplicate submissions).
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.icon, this.outlined = false});
  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final bool outlined;
  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;
  Future<void> _run() async {
    if (_busy || widget.onPressed == null) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _busy
        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.icon != null) ...[Icon(widget.icon, size: 18), const SizedBox(width: 8)],
            Text(widget.label),
          ]);
    final cb = (_busy || widget.onPressed == null) ? null : _run;
    return widget.outlined ? OutlinedButton(onPressed: cb, child: child) : FilledButton(onPressed: cb, child: child);
  }
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(AppException.from(error).message), behavior: SnackBarBehavior.floating));
}

void showInfo(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}
