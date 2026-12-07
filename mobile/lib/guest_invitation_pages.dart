import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'app_theme.dart';
import 'm0_repository.dart';
import 'guest_repository.dart';
import 'status_indicator.dart';
import 'widgets/panic_layout.dart';

class GuestInvitationsPage extends StatefulWidget {
  const GuestInvitationsPage({
    super.key,
    required this.profile,
    required this.gateway,
  });

  final ResidentProfile profile;
  final GuestGateway gateway;

  @override
  State<GuestInvitationsPage> createState() => _GuestInvitationsPageState();
}

class _GuestInvitationsPageState extends State<GuestInvitationsPage> {
  late Future<List<GuestInvitation>> _invitations;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _invitations = widget.gateway.invitations(widget.profile);
  }

  void _reload() {
    setState(() {
      _invitations = widget.gateway.invitations(widget.profile);
    });
  }

  Future<void> _create() async {
    final draft = await showDialog<_GuestInvitationDraft>(
      context: context,
      builder: (_) => const _GuestInvitationForm(),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.gateway.createInvitation(
        profile: widget.profile,
        guestName: draft.guestName,
        validFrom: draft.validFrom,
        validUntil: draft.validUntil,
      );
    } catch (error) {
      _notice('Undangan gagal dibuat: $error');
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    _reload();
    _notice('Undangan berhasil dibuat. Tunjukkan QR kepada tamu.');
  }

  Future<void> _cancel(GuestInvitation invitation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Batalkan undangan?'),
        content: Text('QR untuk ${invitation.guestName} tidak dapat digunakan '
            'lagi setelah dibatalkan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Batalkan undangan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.gateway.cancelInvitation(
        profile: widget.profile,
        invitationId: invitation.id,
      );
    } catch (error) {
      _notice('Undangan gagal dibatalkan: $error');
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    _reload();
    _notice('Undangan dibatalkan.');
  }

  void _showQr(GuestInvitation invitation) => showDialog<void>(
        context: context,
        builder: (_) => _GuestQrDialog(invitation: invitation),
      );

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Undangan tamu')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: FutureBuilder<List<GuestInvitation>>(
              future: _invitations,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: EmptyState(
                        icon: Icons.error_outline,
                        text: 'Undangan gagal dimuat: ${snapshot.error}',
                        actionLabel: 'Coba lagi',
                        onAction: _reload,
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final invitations = snapshot.data!;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Buat satu QR untuk kunjungan tamu',
                                style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 8),
                            Text(
                              'QR tetap berlaku selama rentang waktu undangan. '
                              'Security memindai setiap tamu masuk; tamu tidak '
                              'perlu memindai saat keluar.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 8),
                            Text(widget.profile.address ??
                                'Alamat unit belum tersedia'),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              key: const Key('create_guest_invitation'),
                              onPressed: _busy ? null : _create,
                              icon: const Icon(Icons.person_add_alt_1),
                              label: const Text('Buat undangan'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (invitations.isEmpty)
                      EmptyState(
                        icon: Icons.qr_code_2,
                        text: 'Belum ada undangan tamu.',
                        actionLabel: 'Buat undangan',
                        onAction: _busy ? null : _create,
                      )
                    else ...[
                      Text('Undangan saya',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      for (final invitation in invitations)
                        _GuestInvitationTile(
                          invitation: invitation,
                          busy: _busy,
                          onShowQr: () => _showQr(invitation),
                          onCancel: () => _cancel(invitation),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      );
}

class _GuestInvitationTile extends StatelessWidget {
  const _GuestInvitationTile({
    required this.invitation,
    required this.busy,
    required this.onShowQr,
    required this.onCancel,
  });

  final GuestInvitation invitation;
  final bool busy;
  final VoidCallback onShowQr;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final state = invitation.stateAt(DateTime.now());
    final colors =
        Theme.of(context).extension<StatusColors>() ?? StatusColors.light;
    final status = switch (state) {
      GuestInvitationState.upcoming => (
          'Belum berlaku',
          Icons.schedule,
          colors.pending
        ),
      GuestInvitationState.active => (
          'Aktif',
          Icons.verified_outlined,
          colors.done
        ),
      GuestInvitationState.expired => (
          'Kedaluwarsa',
          Icons.timer_off_outlined,
          colors.progress
        ),
      GuestInvitationState.cancelled => (
          'Dibatalkan',
          Icons.block_outlined,
          colors.escalated
        ),
    };
    final canUse = state == GuestInvitationState.upcoming ||
        state == GuestInvitationState.active;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(invitation.guestName,
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              StatusIndicator(
                label: status.$1,
                icon: status.$2,
                color: status.$3,
              ),
            ]),
            const SizedBox(height: 8),
            Text('Mulai: ${_formatGuestTime(invitation.validFrom)}'),
            Text('Sampai: ${_formatGuestTime(invitation.validUntil)}'),
            if (canUse) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: onShowQr,
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('Tampilkan QR'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : onCancel,
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Batalkan'),
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

class _GuestQrDialog extends StatelessWidget {
  const _GuestQrDialog({required this.invitation});

  final GuestInvitation invitation;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('QR untuk ${invitation.guestName}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox.square(
              dimension: 220,
              child: QrImageView(
                data: invitation.qrToken,
                size: 220,
                backgroundColor: Theme.of(context).colorScheme.surface,
                semanticsLabel: 'QR undangan tamu ${invitation.guestName}',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Tunjukkan atau bagikan QR ini kepada tamu. QR berlaku sampai '
              '${_formatGuestTime(invitation.validUntil)} dan dapat dipakai '
              'untuk beberapa kali masuk.',
              textAlign: TextAlign.center,
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Tutup'),
          ),
        ],
      );
}

class _GuestInvitationDraft {
  const _GuestInvitationDraft({
    required this.guestName,
    required this.validFrom,
    required this.validUntil,
  });

  final String guestName;
  final DateTime validFrom;
  final DateTime validUntil;
}

class _GuestInvitationForm extends StatefulWidget {
  const _GuestInvitationForm();

  @override
  State<_GuestInvitationForm> createState() => _GuestInvitationFormState();
}

class _GuestInvitationFormState extends State<_GuestInvitationForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  late DateTime _validFrom = DateTime.now();
  late DateTime _validUntil = _validFrom.add(const Duration(hours: 2));
  String? _rangeError;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickTime({required bool start}) async {
    final initial = start ? _validFrom : _validUntil;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final picked =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (start) {
        _validFrom = picked;
      } else {
        _validUntil = picked;
      }
      _rangeError = null;
    });
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    if (!_validUntil.isAfter(_validFrom)) {
      setState(() => _rangeError = 'Waktu akhir harus setelah waktu mulai.');
      return;
    }
    Navigator.pop(
      context,
      _GuestInvitationDraft(
        guestName: _name.text.trim(),
        validFrom: _validFrom,
        validUntil: _validUntil,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Buat undangan tamu'),
        content: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Nama tamu'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Masukkan nama tamu.'
                    : null,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Mulai berlaku'),
                subtitle: Text(_formatGuestTime(_validFrom)),
                trailing: IconButton(
                  tooltip: 'Pilih waktu mulai',
                  onPressed: () => _pickTime(start: true),
                  icon: const Icon(Icons.edit_calendar_outlined),
                ),
                onTap: () => _pickTime(start: true),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Berlaku sampai'),
                subtitle: Text(_formatGuestTime(_validUntil)),
                trailing: IconButton(
                  tooltip: 'Pilih waktu akhir',
                  onPressed: () => _pickTime(start: false),
                  icon: const Icon(Icons.edit_calendar_outlined),
                ),
                onTap: () => _pickTime(start: false),
              ),
              if (_rangeError != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_rangeError!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(onPressed: _submit, child: const Text('Buat QR')),
        ],
      );
}

String _formatGuestTime(DateTime value) {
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
