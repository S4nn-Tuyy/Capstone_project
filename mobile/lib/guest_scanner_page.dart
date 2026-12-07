import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:uuid/uuid.dart';

import 'guest_repository.dart';
import 'm0_repository.dart';
import 'app_theme.dart';

typedef GuestScannerBuilder = Widget Function(
  BuildContext context,
  ValueChanged<String> onCode,
);

class GuestQrScannerPage extends StatefulWidget {
  const GuestQrScannerPage({
    super.key,
    required this.profile,
    required this.gateway,
    this.scannerBuilder,
  });

  final ResidentProfile profile;
  final GuestGateway gateway;
  final GuestScannerBuilder? scannerBuilder;

  @override
  State<GuestQrScannerPage> createState() => _GuestQrScannerPageState();
}

class _GuestQrScannerPageState extends State<GuestQrScannerPage> {
  String? _token;
  String? _localUuid;
  String? _error;
  GuestScanResult? _result;
  bool _busy = false;

  void _onCode(String value) {
    if (_busy || _token != null || _result != null || _error != null) return;
    setState(() {
      _token = value.trim();
      _localUuid = const Uuid().v4();
    });
    _validate();
  }

  Future<void> _validate() async {
    final token = _token;
    final localUuid = _localUuid;
    if (token == null || localUuid == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.gateway.scanQr(
        profile: widget.profile,
        qrToken: token,
        localUuid: localUuid,
      );
      if (mounted) setState(() => _result = result);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Validasi gagal. Periksa koneksi internet lalu coba lagi.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _scanNext() => setState(() {
        _token = null;
        _localUuid = null;
        _error = null;
        _result = null;
        _busy = false;
      });

  Widget _scanner(BuildContext context) {
    final builder = widget.scannerBuilder;
    if (builder != null) return builder(context, _onCode);
    return MobileScanner(
      onDetect: (capture) {
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value != null && value.isNotEmpty) {
            _onCode(value);
            break;
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Validasi QR tamu')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Expanded(child: _scanState(context)),
                  const SizedBox(height: 12),
                  if (_result != null || _error != null)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _scanNext,
                        icon: const Icon(Icons.qr_code_scanner),
                        label: const Text('Pindai QR berikutnya'),
                      ),
                    )
                  else
                    Text(
                      'Arahkan kamera ke QR undangan. Validasi memerlukan '
                      'koneksi internet.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _scanState(BuildContext context) {
    if (_busy) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(),
          SizedBox(height: 12),
          Text('Memvalidasi undangan…'),
        ]),
      );
    }
    if (_error != null) {
      return _NoticeCard(
        valid: false,
        icon: Icons.cloud_off_outlined,
        title: 'Belum dapat divalidasi',
        message: _error!,
        action: OutlinedButton.icon(
          onPressed: _validate,
          icon: const Icon(Icons.refresh),
          label: const Text('Coba lagi'),
        ),
      );
    }
    final result = _result;
    if (result != null) {
      return _NoticeCard(
        valid: result.valid,
        icon: result.valid ? Icons.verified_outlined : Icons.cancel_outlined,
        title: result.valid ? 'QR valid — akses diizinkan' : 'QR tidak valid',
        message: result.message,
        details: result.valid
            ? [
                if (result.guestName != null) 'Tamu: ${result.guestName}',
                if (result.hostName != null) 'Penghuni: ${result.hostName}',
                if (result.unitAddress != null) 'Alamat: ${result.unitAddress}',
                if (result.entryAt != null)
                  'Masuk: ${_formatGateTime(result.entryAt!)}',
              ]
            : const [],
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Semantics(
        label: 'Kamera pemindai QR undangan tamu',
        child: _scanner(context),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.valid,
    required this.icon,
    required this.title,
    required this.message,
    this.details = const [],
    this.action,
  });

  final bool valid;
  final IconData icon;
  final String title;
  final String message;
  final List<String> details;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors =
        Theme.of(context).extension<StatusColors>() ?? StatusColors.light;
    final color = valid ? colors.done : Theme.of(context).colorScheme.error;
    return Center(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: color),
                const SizedBox(height: 12),
                Text(title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center),
                for (final detail in details) ...[
                  const SizedBox(height: 8),
                  Text(detail, textAlign: TextAlign.center),
                ],
                if (action != null) ...[
                  const SizedBox(height: 16),
                  action!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _formatGateTime(DateTime value) {
  final local = value.toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  String twoDigits(int part) => part.toString().padLeft(2, '0');
  return '${local.day} ${months[local.month - 1]} ${local.year}, '
      '${twoDigits(local.hour)}.${twoDigits(local.minute)}';
}
