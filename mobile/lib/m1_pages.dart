import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'broadcast_pages.dart';
import 'broadcast_repository.dart';
import 'm0_repository.dart';
import 'm1_repository.dart';
import 'push_notification_action.dart';
import 'widgets/panic_layout.dart';

String _incidentKindLabel(String value) => value
    .split('_')
    .map((part) =>
        part.isEmpty ? part : '${part[0].toUpperCase()}${part.substring(1)}')
    .join(' ');

String _incidentStatusLabel(String value) => switch (value) {
      'aktif' => 'Aktif',
      'ditangani' => 'Ditangani',
      'selesai' => 'Selesai',
      'alarm_palsu' => 'Alarm palsu',
      _ => _incidentKindLabel(value),
    };

String _formatIncidentTime(DateTime value) {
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

class PanicButtonPage extends StatefulWidget {
  const PanicButtonPage({
    super.key,
    required this.profile,
    required this.gateway,
  });

  final ResidentProfile profile;
  final PanicGateway gateway;

  @override
  State<PanicButtonPage> createState() => _PanicButtonPageState();
}

class _PanicButtonPageState extends State<PanicButtonPage>
    with WidgetsBindingObserver {
  late Future<List<EmergencyContact>> _contacts;
  late Future<List<IncidentSummary>> _incidents;
  late Future<List<IncidentSummary>> _history;
  late Future<List<IncidentSummary>> _incomingIncidents;
  StreamSubscription<void>? _changes;
  Timer? _countdown;
  Timer? _retryTimer;
  int _secondsLeft = 0;
  bool _training = false;
  bool _sending = false;
  String _kind = 'keamanan';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _changes = widget.gateway.watchChanges(widget.profile.id).listen((_) {
      if (mounted) _load();
    });
    _retryTimer =
        Timer.periodic(const Duration(seconds: 10), (_) => _retryQueue());
    _retryQueue();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdown?.cancel();
    _retryTimer?.cancel();
    _changes?.cancel();
    widget.gateway.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _retryQueue();
  }

  void _load() {
    _contacts = widget.gateway.contacts(widget.profile.rtId!);
    _incidents = widget.gateway.myActiveIncidents(widget.profile.id);
    _history = widget.gateway.myIncidentHistory(widget.profile.id);
    _incomingIncidents = widget.gateway.incomingIncidents(widget.profile.id);
    if (mounted) setState(() {});
  }

  Future<void> _retryQueue() async {
    try {
      final delivered = await widget.gateway.retryPending();
      if (delivered > 0 && mounted) {
        _load();
        _notice('$delivered alert tertunda berhasil dikirim ke server.');
      }
    } catch (_) {
      // The queued event stays on-device and is retried later.
    }
  }

  void _startCountdown() {
    if (_sending || _countdown != null) return;
    setState(() => _secondsLeft = 3);
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        _countdown = null;
        setState(() => _secondsLeft = 0);
        _sendAlert();
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  void _cancelCountdown() {
    _countdown?.cancel();
    _countdown = null;
    setState(() => _secondsLeft = 0);
  }

  Future<void> _sendAlert() async {
    if (_training) {
      _notice(
          'Mode latihan: alert tidak disimpan dan tidak dikirim ke penerima.');
      return;
    }
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final result = await widget.gateway.send(_kind);
      _notice(result.message ??
          (result.queued
              ? 'Alert menunggu koneksi dan akan dicoba ulang.'
              : 'Alert terkirim.'));
      _load();
    } catch (error) {
      _notice('Alert tidak terkirim: $error. Gunakan kontak darurat di bawah.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _respond(IncidentSummary incident, String response) async {
    setState(() => _sending = true);
    try {
      await widget.gateway.respond(incident.id, response);
      _notice('Respons alert berhasil dikirim.');
      _load();
    } catch (error) {
      _notice('Gagal mengirim respons: $error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _call(EmergencyContact contact) async {
    final uri = Uri(scheme: 'tel', path: contact.phone);
    try {
      if (!await launchUrl(uri)) {
        throw StateError('Perangkat tidak mendukung panggilan langsung.');
      }
    } catch (_) {
      if (mounted) _notice('Hubungi ${contact.name}: ${contact.phone}');
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Darurat')),
        body: PanicLayout(
          name: widget.profile.name,
          address: widget.profile.address ?? 'Alamat belum tersedia',
          types: const [
            PanicType('keamanan', 'Keamanan', Icons.shield_outlined),
            PanicType(
                'kebakaran', 'Kebakaran', Icons.local_fire_department_outlined),
            PanicType('medis', 'Medis', Icons.medical_services_outlined),
            PanicType('lainnya', 'Lainnya', Icons.help_outline),
          ],
          selectedType: _kind,
          onTypeChanged: _secondsLeft > 0 || _sending
              ? null
              : (value) => setState(() => _kind = value),
          practiceMode: _training,
          onPracticeChanged: _secondsLeft > 0 || _sending
              ? null
              : (value) => setState(() => _training = value),
          onSos: _sending ? null : _startCountdown,
          countdownSeconds: _secondsLeft,
          onCancelCountdown: _cancelCountdown,
          sending: _sending,
          activeIncidents: _activeIncidents(),
          incidentHistory: _incidentHistory(),
          incomingAlerts: _incomingAlerts(),
          contacts: _emergencyContacts(),
        ),
      );

  Widget _activeIncidents() => FutureBuilder<List<IncidentSummary>>(
        future: _incidents,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.error_outline,
              text: 'Insiden aktif belum dapat dimuat.',
              isError: true,
              actionLabel: 'Coba lagi',
              actionKey: const Key('retry_active_incidents'),
              onAction: _load,
            );
          }
          if (!snapshot.hasData) {
            return const PanicListLoading(label: 'Memuat insiden aktif');
          }
          if (snapshot.data!.isEmpty) {
            return EmptyState(
              icon: Icons.inbox_outlined,
              text: 'Tidak ada insiden aktif.',
              actionLabel: 'Muat ulang',
              actionKey: const Key('refresh_active_incidents'),
              onAction: _load,
            );
          }
          return Column(
            children: [
              for (final incident in snapshot.data!)
                _IncidentCard(
                  incident: incident,
                  gateway: widget.gateway,
                  showResponses: true,
                ),
            ],
          );
        },
      );

  Widget _incidentHistory() => FutureBuilder<List<IncidentSummary>>(
        future: _history,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.error_outline,
              text: 'Riwayat insiden belum dapat dimuat.',
              isError: true,
              actionLabel: 'Coba lagi',
              actionKey: const Key('retry_incident_history'),
              onAction: _load,
            );
          }
          if (!snapshot.hasData) {
            return const PanicListLoading(label: 'Memuat riwayat insiden');
          }
          if (snapshot.data!.isEmpty) {
            return EmptyState(
              icon: Icons.history,
              text: 'Belum ada insiden selesai atau alarm palsu.',
              actionLabel: 'Muat ulang',
              actionKey: const Key('refresh_incident_history'),
              onAction: _load,
            );
          }
          return Column(
            children: [
              for (final incident in snapshot.data!)
                ListTile(
                  key: Key('incident_history_${incident.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    incident.status == 'selesai'
                        ? Icons.check_circle_outline
                        : Icons.warning_amber_rounded,
                  ),
                  title: Text(
                    '${_incidentKindLabel(incident.kind)} · '
                    '${_incidentStatusLabel(incident.status)}',
                  ),
                  subtitle: Text(
                    '${incident.location}\n'
                    '${_formatIncidentTime(incident.createdAt)}',
                  ),
                  isThreeLine: true,
                ),
            ],
          );
        },
      );

  Widget _incomingAlerts() => FutureBuilder<List<IncidentSummary>>(
        future: _incomingIncidents,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.error_outline,
              text: 'Alert masuk belum dapat dimuat.',
              isError: true,
              actionLabel: 'Coba lagi',
              actionKey: const Key('retry_incoming_alerts'),
              onAction: _load,
            );
          }
          if (!snapshot.hasData) {
            return const PanicListLoading(label: 'Memuat alert masuk');
          }
          if (snapshot.data!.isEmpty) {
            return EmptyState(
              icon: Icons.notifications_none_outlined,
              text: 'Tidak ada alert masuk yang aktif.',
              actionLabel: 'Muat ulang',
              actionKey: const Key('refresh_incoming_alerts'),
              onAction: _load,
            );
          }
          return Column(
            children: [
              for (final incident in snapshot.data!)
                _IncidentCard(
                  incident: incident,
                  gateway: widget.gateway,
                  showResponses: false,
                  actions: incident.recipientResponse == 'menunggu'
                      ? [
                          OutlinedButton.icon(
                            key: Key('respond_${incident.id}_menuju'),
                            onPressed: _sending
                                ? null
                                : () => _respond(incident, 'menuju'),
                            icon: const Icon(Icons.directions_run),
                            label: const Text('Saya menuju'),
                          ),
                          OutlinedButton(
                            key: Key('respond_${incident.id}_tidak_bisa'),
                            onPressed: _sending
                                ? null
                                : () => _respond(incident, 'tidak_bisa'),
                            child: const Text('Tidak bisa'),
                          ),
                        ]
                      : const [],
                ),
            ],
          );
        },
      );

  Widget _emergencyContacts() => FutureBuilder<List<EmergencyContact>>(
        future: _contacts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.error_outline,
              text: 'Kontak darurat belum dapat dimuat.',
              isError: true,
              actionLabel: 'Coba lagi',
              actionKey: const Key('retry_emergency_contacts'),
              onAction: _load,
            );
          }
          if (!snapshot.hasData) {
            return const PanicListLoading(label: 'Memuat kontak darurat');
          }
          if (snapshot.data!.isEmpty) {
            return EmptyState(
              icon: Icons.call_outlined,
              text: 'Kontak belum disiapkan pengurus. Jika darurat, '
                  'hubungi layanan resmi setempat.',
              actionLabel: 'Periksa lagi',
              actionKey: const Key('refresh_emergency_contacts'),
              onAction: _load,
            );
          }
          return Column(
            children: [
              for (final contact in snapshot.data!)
                ContactTile(
                  name: contact.name,
                  role: '${contact.type ?? 'Umum'} - ${contact.phone}',
                  onCall: () => _call(contact),
                ),
            ],
          );
        },
      );
}

class IncidentInboxPage extends StatefulWidget {
  const IncidentInboxPage({
    super.key,
    required this.profile,
    required this.gateway,
    required this.onSignOut,
    this.broadcastGateway,
    this.onEnableNotifications,
    this.onOpenBroadcast,
    this.onManageResidents,
    this.onManageTickets,
    this.onManageSlaRules,
    this.onOpenGate,
    this.onRecordManualGuest,
  });

  final ResidentProfile profile;
  final PanicGateway gateway;
  final Future<void> Function() onSignOut;
  final BroadcastGateway? broadcastGateway;
  final Future<bool> Function()? onEnableNotifications;
  final VoidCallback? onOpenBroadcast;
  final VoidCallback? onManageResidents;
  final VoidCallback? onManageTickets;
  final VoidCallback? onManageSlaRules;
  final VoidCallback? onOpenGate;
  final VoidCallback? onRecordManualGuest;

  @override
  State<IncidentInboxPage> createState() => _IncidentInboxPageState();
}

class _IncidentInboxPageState extends State<IncidentInboxPage> {
  late Future<List<IncidentSummary>> _incidents;
  StreamSubscription<void>? _changes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _incidents = widget.gateway.activeIncidents();
    _changes = widget.gateway
        .watchChanges(widget.profile.id)
        .listen((_) => _refresh());
  }

  @override
  void dispose() {
    _changes?.cancel();
    widget.gateway.dispose();
    super.dispose();
  }

  void _refresh() =>
      setState(() => _incidents = widget.gateway.activeIncidents());

  Future<void> _act(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal: $error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasGateActions =
        widget.onOpenGate != null || widget.onRecordManualGuest != null;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Insiden darurat'),
        actions: [
          if (widget.onManageResidents != null)
            IconButton(
              key: const Key('manage_residents'),
              tooltip: 'Kelola data warga',
              onPressed: widget.onManageResidents,
              icon: const Icon(Icons.people_alt_outlined),
            ),
          if (widget.onOpenBroadcast != null && widget.broadcastGateway != null)
            BroadcastShortcut(
              profileId: widget.profile.id,
              gateway: widget.broadcastGateway!,
              onPressed: widget.onOpenBroadcast!,
            )
          else if (widget.onOpenBroadcast != null)
            IconButton(
              key: const Key('open_broadcast'),
              tooltip: 'Pengumuman',
              onPressed: widget.onOpenBroadcast,
              icon: const Icon(Icons.campaign_outlined),
            ),
          IconButton(
            tooltip: 'Segarkan',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Keluar',
            onPressed: widget.onSignOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.onEnableNotifications != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Align(
                alignment: Alignment.centerRight,
                child: PushNotificationAction(
                  onEnable: widget.onEnableNotifications!,
                ),
              ),
            ),
          if (hasGateActions)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: colors.primaryContainer,
                            foregroundColor: colors.onPrimaryContainer,
                            child: const Icon(Icons.door_front_door_outlined),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Akses gerbang',
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Validasi undangan atau catat kunjungan tamu.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                          color: colors.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (widget.onOpenGate != null) ...[
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('open_guest_qr_scanner'),
                            onPressed: widget.onOpenGate,
                            icon: const Icon(Icons.qr_code_scanner),
                            label: const Text('Validasi QR tamu'),
                          ),
                        ),
                      ],
                      if (widget.onRecordManualGuest != null) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            key: const Key('open_manual_guest_log'),
                            onPressed: widget.onRecordManualGuest,
                            icon: const Icon(Icons.edit_note_outlined),
                            label: const Text('Catat tamu manual'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          if (widget.onManageTickets != null || widget.onManageSlaRules != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (widget.onManageTickets != null)
                    OutlinedButton.icon(
                      key: const Key('manage_tickets'),
                      onPressed: widget.onManageTickets,
                      icon: const Icon(Icons.confirmation_number_outlined),
                      label: const Text('Kelola tiket wilayah'),
                    ),
                  if (widget.onManageSlaRules != null)
                    OutlinedButton.icon(
                      key: const Key('manage_ticket_sla'),
                      onPressed: widget.onManageSlaRules,
                      icon: const Icon(Icons.schedule_outlined),
                      label: const Text('Atur SLA tiket'),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: colors.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Insiden aktif',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        'Laporan darurat yang perlu ditindaklanjuti.',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<IncidentSummary>>(
              future: _incidents,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Gagal memuat insiden: ${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final incidents = snapshot.data!;
                if (incidents.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.inbox_outlined,
                            size: 48,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Tidak ada insiden aktif.',
                            style: Theme.of(context).textTheme.titleMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Laporan darurat baru akan muncul di sini.',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: colors.onSurfaceVariant),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: incidents.length,
                  itemBuilder: (context, index) {
                    final incident = incidents[index];
                    return _IncidentCard(
                      incident: incident,
                      gateway: widget.gateway,
                      showResponses: false,
                      actions: [
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _act(() => widget.gateway
                                  .respond(incident.id, 'menuju')),
                          icon: const Icon(Icons.directions_run),
                          label: const Text('Saya menuju'),
                        ),
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _act(() => widget.gateway
                                  .respond(incident.id, 'tidak_bisa')),
                          child: const Text('Tidak bisa'),
                        ),
                        if (incident.status == 'aktif')
                          FilledButton.tonal(
                            onPressed: _busy
                                ? null
                                : () => _act(() => widget.gateway
                                    .updateStatus(incident.id, 'ditangani')),
                            child: const Text('Tandai ditangani'),
                          ),
                        if (incident.status == 'ditangani') ...[
                          FilledButton.tonal(
                            onPressed: _busy
                                ? null
                                : () => _act(() => widget.gateway
                                    .updateStatus(incident.id, 'selesai')),
                            child: const Text('Selesai'),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _confirmFalseAlarm(incident),
                            child: const Text('Alarm palsu'),
                          ),
                        ],
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmFalseAlarm(IncidentSummary incident) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tandai alarm palsu?'),
        content: const Text('Gunakan hanya setelah insiden diperiksa.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Konfirmasi')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _act(() => widget.gateway.updateStatus(incident.id, 'alarm_palsu'));
    }
  }
}

class _IncidentCard extends StatelessWidget {
  const _IncidentCard({
    required this.incident,
    required this.gateway,
    required this.showResponses,
    this.actions = const [],
  });

  final IncidentSummary incident;
  final PanicGateway gateway;
  final bool showResponses;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (!showResponses) {
      return _card(
        responderCount: 0,
        note: 'Respons Anda: ${_responseLabel(incident.recipientResponse)}',
      );
    }

    return FutureBuilder<int>(
      future: gateway.responders(incident.id),
      builder: (context, snapshot) => _card(
        responderCount: snapshot.data ?? 0,
        note: snapshot.hasError
            ? 'Jumlah penerima belum dapat dimuat.'
            : snapshot.hasData
                ? '${snapshot.data} penerima menyatakan menuju lokasi.'
                : 'Memuat respons penerima…',
      ),
    );
  }

  Widget _card({required int responderCount, required String note}) => Column(
        children: [
          IncidentCard(
            typeLabel: _incidentKindLabel(incident.kind),
            statusLabel: _incidentStatusLabel(incident.status),
            location: incident.location,
            createdAt: _formatIncidentTime(incident.createdAt),
            escalated: incident.escalatedAt != null,
            stage: _stage(responderCount),
            note: note,
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: actions),
          ],
        ],
      );

  int _stage(int responderCount) {
    if (incident.status == 'selesai') return 2;
    if (responderCount > 0 || incident.recipientResponse == 'menuju') return 1;
    return 0;
  }

  String _responseLabel(String? response) => switch (response) {
        'menuju' => 'Saya menuju lokasi',
        'tidak_bisa' => 'Tidak bisa membantu',
        _ => 'Menunggu respons',
      };
}
