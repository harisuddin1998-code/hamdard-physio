import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/errors.dart';
import '../core/i18n.dart';

/// FutureBuilder with pull-to-refresh, loading and error states.
class AsyncList<T> extends StatefulWidget {
  const AsyncList({super.key, required this.load, required this.builder, this.empty});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() refresh) builder;
  final Widget? empty;

  @override
  State<AsyncList<T>> createState() => AsyncListState<T>();
}

class AsyncListState<T> extends State<AsyncList<T>> {
  late Future<T> _future = widget.load();

  Future<void> refresh() async {
    final f = widget.load();
    setState(() => _future = f);
    try {
      await f;
    } catch (_) {/* shown by FutureBuilder */}
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: refresh,
      child: FutureBuilder<T>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            logError(snap.error!, snap.stackTrace);
            return ListView(children: [
              const SizedBox(height: 80),
              Icon(Icons.cloud_off, size: 48, color: Theme.of(context).colorScheme.error),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(errorText(snap.error!), textAlign: TextAlign.center),
              ),
              Center(child: TextButton(onPressed: refresh, child: const Text('Retry · دوبارہ کوشش'))),
            ]);
          }
          final data = snap.data as T;
          if (widget.empty != null && data is List && data.isEmpty) {
            return ListView(children: [const SizedBox(height: 80), widget.empty!]);
          }
          return widget.builder(context, data, refresh);
        },
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.icon, this.label, {super.key});
  final IconData icon;
  final Bi label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          BiText(label, center: true, style: Theme.of(context).textTheme.bodyLarge),
        ]),
      );
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  static Color color(String s) => switch (s) {
        'POSTED' || 'ACCEPTED' || 'PENDING_CALL' => const Color(0xFFB26A00),
        'CALL_CONFIRMED' || 'ARRIVED' => const Color(0xFF1565C0),
        'COMPLETED' => const Color(0xFF6A1B9A),
        'SETTLED' => const Color(0xFF2E7D32),
        'DISPUTED' => const Color(0xFFC62828),
        _ => const Color(0xFF616161),
      };

  @override
  Widget build(BuildContext context) {
    final c = color(status);
    final label = statusLabels[status]?.$1 ?? status;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow(this.icon, this.text, {super.key, this.trailing});
  final IconData icon;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
          if (trailing != null) trailing!,
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.label, {super.key});
  final Bi label;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(bi(label), style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
      );
}

class CallButton extends StatelessWidget {
  const CallButton(this.phone, {super.key});
  final String? phone;
  @override
  Widget build(BuildContext context) => phone == null
      ? const SizedBox.shrink()
      : IconButton.filledTonal(
          tooltip: 'Call $phone',
          icon: const Icon(Icons.call),
          onPressed: () => launchUrl(Uri.parse('tel:$phone')),
        );
}

/// Bounded width on tablets/desktop so mobile-first layouts stay readable.
class Narrow extends StatelessWidget {
  const Narrow({super.key, required this.child, this.maxWidth = 640});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) =>
      Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child));
}

Future<String?> askText(BuildContext context, {required String title, String? hint, bool required = true}) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, maxLines: 3, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: () {
            if (required && c.text.trim().isEmpty) return;
            Navigator.pop(ctx, c.text.trim());
          },
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

Future<DateTime?> pickDateTime(BuildContext context, {DateTime? initial}) async {
  final now = DateTime.now();
  final d = await showDatePicker(
    context: context,
    firstDate: now,
    lastDate: now.add(const Duration(days: 60)),
    initialDate: initial ?? now,
  );
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(
    context: context,
    initialTime: initial != null ? TimeOfDay.fromDateTime(initial) : const TimeOfDay(hour: 17, minute: 0),
  );
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}
