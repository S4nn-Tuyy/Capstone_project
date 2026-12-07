import 'package:flutter/material.dart';

class PushNotificationAction extends StatefulWidget {
  const PushNotificationAction({
    super.key,
    required this.onEnable,
  });

  final Future<bool> Function() onEnable;

  @override
  State<PushNotificationAction> createState() => _PushNotificationActionState();
}

class _PushNotificationActionState extends State<PushNotificationAction> {
  bool _busy = false;
  bool _enabled = false;

  Future<void> _enable() async {
    if (_busy || _enabled) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final enabled = await widget.onEnable();
      if (!mounted) return;
      setState(() => _enabled = enabled);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            enabled
                ? 'Notifikasi aktif di perangkat ini.'
                : 'Notifikasi tidak diaktifkan. Periksa izin browser.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Gagal mengaktifkan notifikasi: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        key: const Key('enable_push_notifications'),
        onPressed: _busy || _enabled ? null : _enable,
        icon: _busy
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(_enabled
                ? Icons.notifications_active
                : Icons.notifications_active_outlined),
        label: Text(_busy
            ? 'Mengaktifkan...'
            : _enabled
                ? 'Notifikasi aktif'
                : 'Aktifkan notifikasi'),
      );
}
