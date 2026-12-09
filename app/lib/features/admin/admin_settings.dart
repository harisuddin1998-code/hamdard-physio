import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../data/ops_api.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

String _size(num b) => b > 1e6 ? '${(b / 1e6).toStringAsFixed(1)} MB' : '${(b / 1e3).toStringAsFixed(0)} KB';
String _when(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return iso;
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.day}/${d.month}/${d.year} ${p(d.hour)}:${p(d.minute)}';
}

Future<void> downloadBackup(BuildContext context, String name) async {
  try {
    await launchUrl(Uri.parse(await Ops.backupUrl(name)), mode: LaunchMode.externalApplication);
    await Future<void>.delayed(const Duration(seconds: 2));
    Ops.changed.value++;
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// Red / amber banners shown above every admin tab: WhatsApp not linked, backup waiting to be downloaded.
class OpsAlerts extends StatefulWidget {
  const OpsAlerts({super.key, required this.openSettings});
  final VoidCallback openSettings;
  @override
  State<OpsAlerts> createState() => _OpsAlertsState();
}

class _OpsAlertsState extends State<OpsAlerts> {
  Map<String, dynamic>? _s;
  Timer? _t;

  Future<void> _load() async {
    try {
      final s = await Ops.status();
      if (mounted) setState(() => _s = s);
    } catch (_) {/* banner is best-effort */}
  }

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 60), (_) => _load());
    Ops.changed.addListener(_load);
  }

  @override
  void dispose() {
    _t?.cancel();
    Ops.changed.removeListener(_load);
    super.dispose();
  }

  Widget _bar(Color c, IconData icon, String text, String action, VoidCallback onTap) => Container(
        width: double.infinity,
        color: c.withValues(alpha: .12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Icon(icon, color: c, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: c, fontWeight: FontWeight.w600))),
          TextButton(onPressed: onTap, child: Text(action)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const SizedBox.shrink();
    final wa = s['whatsapp'] as Map<String, dynamic>;
    final b = s['backups'] as Map<String, dynamic>;
    final latest = b['latest'] as Map<String, dynamic>?;
    return Column(children: [
      if (s['otp_mode'] == 'whatsapp' && wa['status'] != 'open')
        _bar(AppColors.danger, Icons.sms_failed_outlined,
            'WhatsApp is not linked — nobody can receive a login code, so patients and doctors cannot sign in.',
            'Link now', widget.openSettings),
      if (b['needs_download'] == true && latest != null)
        _bar(AppColors.warning, Icons.cloud_download_outlined,
            'Backup ${latest['name']} (${_size(latest['size'] as num)}) is waiting — download it to your own computer.',
            'Download', () => downloadBackup(context, latest['name'] as String)),
    ]);
  }
}

class AdminSettings extends StatefulWidget {
  const AdminSettings({super.key});
  @override
  State<AdminSettings> createState() => _AdminSettingsState();
}

class _AdminSettingsState extends State<AdminSettings> {
  Map<String, dynamic>? _s;
  Object? _err;
  bool _busy = false;
  Timer? _t;

  Future<void> _load() async {
    try {
      final s = await Ops.status();
      if (mounted) setState(() { _s = s; _err = null; });
    } catch (e) {
      if (mounted) setState(() => _err = e);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() action, {String? ok}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (ok != null && mounted) showOk(context, ok);
      await _load();
      Ops.changed.value++;
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) {
      return _err != null
          ? Center(child: Text(errorText(_err!)))
          : const Center(child: CircularProgressIndicator());
    }
    return Narrow(
      maxWidth: 820,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        _whatsapp(s),
        const SizedBox(height: 14),
        _locks(s),
        const SizedBox(height: 14),
        _backups(s),
      ]),
    );
  }

  Widget _head(IconData i, Color c, String title, Widget trailing) => Row(children: [
        IconBadge(i, color: c, size: 40),
        const SizedBox(width: 12),
        Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
        trailing,
      ]);

  Widget _whatsapp(Map<String, dynamic> s) {
    final wa = s['whatsapp'] as Map<String, dynamic>;
    final status = wa['status'] as String;
    final mode = s['otp_mode'] as String;
    final (label, color) = switch (status) {
      'open' => ('Connected · +${wa['number']}', AppColors.success),
      'qr' => ('Waiting for scan', AppColors.warning),
      'connecting' => ('Connecting…', AppColors.warning),
      _ => ('Not linked', AppColors.danger),
    };
    final qr = wa['qr'] as String?;
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _head(Icons.chat_rounded, const Color(0xFF25D366), 'WhatsApp login codes', Pill(label, color: color)),
        const SizedBox(height: 12),
        Text(
            mode == 'whatsapp'
                ? 'Every patient and doctor who signs in gets a random 6-digit code on WhatsApp, sent from the number you link here. '
                    'The code lasts 5 minutes. Once signed in, a user stays signed in until they log out themselves.'
                : 'This server is in test mode (OTP mode: $mode), so WhatsApp is not used for login. '
                    'On the live server it switches on automatically.',
            style: const TextStyle(color: AppColors.muted, height: 1.4)),
        if (status == 'qr' && qr != null) ...[
          const SizedBox(height: 14),
          Center(
              child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.line)),
            child: Image.memory(base64Decode(qr.split(',').last), width: 260, height: 260, gaplessPlayback: true),
          )),
          const SizedBox(height: 10),
          const Text('On the phone: WhatsApp → ⋮ / Settings → Linked devices → Link a device → scan this code.\nThe code refreshes by itself.',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
        ],
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 8, children: [
          if (status == 'off' || status == 'connecting')
            FilledButton.icon(
                onPressed: _busy ? null : () => _do(() async { await Ops.waConnect(); }),
                icon: const Icon(Icons.qr_code_2_rounded),
                label: const Text('Link WhatsApp')),
          if (status == 'open') ...[
            OutlinedButton.icon(
                onPressed: _busy ? null : () => _do(Ops.waTest, ok: 'Test message sent to your WhatsApp'),
                icon: const Icon(Icons.send_rounded),
                label: const Text('Send test to myself')),
            OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: _busy ? null : () => _confirmUnlink(),
                icon: const Icon(Icons.link_off_rounded),
                label: const Text('Unlink')),
          ],
          if (status == 'qr')
            TextButton(onPressed: _busy ? null : () => _do(() async { await Ops.waLogout(); }), child: const Text('Cancel')),
        ]),
        const SizedBox(height: 10),
        const Text('Note: this uses WhatsApp Web (unofficial). Use a dedicated business number, not your personal one — '
            'WhatsApp can ban a number that sends many messages. The server limits itself to 1 code per 30 s and 5 per hour per number.',
            style: TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.4)),
      ]),
    );
  }

  Future<void> _confirmUnlink() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Unlink WhatsApp?'),
        content: const Text('Nobody will be able to sign in until a WhatsApp number is linked again. Users who are already signed in stay signed in.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Unlink')),
        ],
      ),
    );
    if (yes == true) await _do(() async { await Ops.waLogout(); });
  }

  Widget _locks(Map<String, dynamic> s) {
    final locks = (s['locks'] as List).cast<Map<String, dynamic>>();
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _head(Icons.shield_outlined, AppColors.info, 'Login protection',
            Pill(locks.isEmpty ? 'No locked numbers' : '${locks.length} locked', color: locks.isEmpty ? AppColors.success : AppColors.warning)),
        const SizedBox(height: 10),
        const Text('After 5 wrong codes a phone number is locked for 6 hours. If a real patient is locked out (and you have verified them on call), unlock them here.',
            style: TextStyle(color: AppColors.muted, height: 1.4)),
        for (final l in locks)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock_clock_outlined, color: AppColors.warning),
            title: Text('+${l['phone']}'),
            subtitle: Text('Locked until ${_when(l['locked_until'] as String)}'),
            trailing: TextButton(
                onPressed: _busy ? null : () => _do(() => Ops.unlock(l['phone'] as String), ok: 'Unlocked'),
                child: const Text('Unlock')),
          ),
      ]),
    );
  }

  Widget _backups(Map<String, dynamic> s) {
    final b = s['backups'] as Map<String, dynamic>;
    final list = (b['backups'] as List).cast<Map<String, dynamic>>();
    final waiting = b['needs_download'] == true;
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _head(Icons.backup_outlined, AppColors.violet, 'Backups',
            Pill(waiting ? 'Download pending' : (list.isEmpty ? 'None yet' : 'Downloaded'), color: waiting ? AppColors.warning : AppColors.success)),
        const SizedBox(height: 10),
        const Text('A backup has the whole database plus every uploaded file (CNIC photos, doctor documents). The server makes one every day and keeps the last 7. '
            'A copy that stays on the server is lost if the server is lost — download the latest one to your own computer and keep it private (it contains patient CNICs).',
            style: TextStyle(color: AppColors.muted, height: 1.4)),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
              onPressed: _busy || b['running'] == true ? null : () => _do(Ops.createBackup, ok: 'Backup created'),
              icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_rounded),
              label: const Text('Create backup now')),
        ),
        for (final x in list)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(x['downloaded_at'] == null ? Icons.cloud_download_outlined : Icons.check_circle, color: x['downloaded_at'] == null ? AppColors.warning : AppColors.success),
            title: Text(x['name'] as String, style: const TextStyle(fontSize: 14)),
            subtitle: Text('${_when(x['created'] as String)} · ${_size(x['size'] as num)}${x['downloaded_at'] == null ? '' : ' · downloaded ${_when(x['downloaded_at'] as String)}'}'),
            trailing: IconButton(
                tooltip: 'Download',
                icon: const Icon(Icons.download_rounded),
                onPressed: () => downloadBackup(context, x['name'] as String)),
          ),
      ]),
    );
  }
}
