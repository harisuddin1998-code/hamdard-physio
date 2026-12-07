import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/errors.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import 'ui.dart';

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
    if (!mounted) return;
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
          if (snap.connectionState != ConnectionState.done && !snap.hasData) {
            return const SkeletonList();
          }
          if (snap.hasError) {
            logError(snap.error!, snap.stackTrace);
            return ListView(padding: const EdgeInsets.all(24), children: [
              const SizedBox(height: 60),
              const Center(child: IconBadge(Icons.wifi_off_rounded, color: AppColors.danger, size: 72)),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(errorText(snap.error!), textAlign: TextAlign.center),
              ),
              Center(
                child: FilledButton.tonalIcon(
                  onPressed: refresh,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(bi(('Retry', 'دوبارہ کوشش'))),
                ),
              ),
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
  Widget build(BuildContext context) => FadeSlideIn(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(children: [
            Container(
              width: 112,
              height: 112,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.mint),
              child: Icon(icon, size: 52, color: AppColors.primary),
            ),
            const SizedBox(height: 20),
            BiText(label, center: true, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: AppColors.muted)),
          ]),
        ),
      );
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  static Color color(String s) => switch (s) {
        'POSTED' || 'ACCEPTED' || 'PENDING_CALL' => AppColors.warning,
        'CALL_CONFIRMED' || 'ARRIVED' => AppColors.info,
        'COMPLETED' => AppColors.violet,
        'SETTLED' => AppColors.success,
        'DISPUTED' => AppColors.danger,
        _ => AppColors.muted,
      };

  @override
  Widget build(BuildContext context) {
    final c = color(status);
    final label = statusLabels[status] != null ? bi(statusLabels[status]!) : status;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(30)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Flexible(child: Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12))),
      ]),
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
          Icon(icon, size: 18, color: AppColors.primary.withValues(alpha: 0.75)),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(color: AppColors.ink))),
          if (trailing != null) trailing!,
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.label, {super.key});
  final Bi label;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(children: [
          Container(width: 4, height: 18, decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 10),
          Expanded(
            child: Text(bi(label),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: AppColors.ink)),
          ),
        ]),
      );
}

class CallButton extends StatelessWidget {
  const CallButton(this.phone, {super.key});
  final String? phone;
  @override
  Widget build(BuildContext context) => phone == null
      ? const SizedBox.shrink()
      : IconButton.filledTonal(
          tooltip: '${tr('Call', 'کال کریں')} $phone',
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
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel', 'واپس'))),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: () {
            if (required && c.text.trim().isEmpty) return;
            Navigator.pop(ctx, c.text.trim());
          },
          child: Text(tr('OK', 'ٹھیک ہے')),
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
    initialTime: initial != null
        ? TimeOfDay.fromDateTime(initial)
        // Evening by default, but never a time that has already passed today.
        : (DateUtils.isSameDay(d, now) && now.hour >= 16)
            ? (now.hour >= 23 ? const TimeOfDay(hour: 23, minute: 59) : TimeOfDay(hour: now.hour + 1, minute: 0))
            : const TimeOfDay(hour: 17, minute: 0),
  );
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}
