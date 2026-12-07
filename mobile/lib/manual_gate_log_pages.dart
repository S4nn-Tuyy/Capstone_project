import 'package:flutter/material.dart';

import 'manual_gate_log_repository.dart';
import 'm0_repository.dart';

class ManualGateLogPage extends StatefulWidget {
  const ManualGateLogPage({
    super.key,
    required this.profile,
    required this.gateway,
  });

  final ResidentProfile profile;
  final ManualGateGateway gateway;

  @override
  State<ManualGateLogPage> createState() => _ManualGateLogPageState();
}

class _ManualGateLogPageState extends State<ManualGateLogPage> {
  final _formKey = GlobalKey<FormState>();
  final _guestName = TextEditingController();
  final _phone = TextEditingController();
  final _plate = TextEditingController();
  late Future<_ManualGateData> _data;
  String? _destinationId;
  String _decision = 'diizinkan';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  @override
  void dispose() {
    _guestName.dispose();
    _phone.dispose();
    _plate.dispose();
    super.dispose();
  }

  Future<_ManualGateData> _load() async {
    final destinations = await widget.gateway.destinations(widget.profile);
    if (_destinationId == null ||
        !destinations.any((item) => item.id == _destinationId)) {
      _destinationId = destinations.isEmpty ? null : destinations.first.id;
    }
    final entries = await widget.gateway.entries(widget.profile);
    return _ManualGateData(destinations: destinations, entries: entries);
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _data = next);
    await next;
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final destinationId = _destinationId;
    if (destinationId == null) {
      _notice('Belum ada tujuan rumah yang dapat dipilih.');
      return;
    }

    final decision = _decision;
    setState(() => _busy = true);
    try {
      await widget.gateway.recordEntry(
        profile: widget.profile,
        destinationId: destinationId,
        guestName: _guestName.text,
        phone: _phone.text,
        plate: _plate.text,
        decision: decision,
      );
      if (!mounted) return;
      _guestName.clear();
      _phone.clear();
      _plate.clear();
      final next = _load();
      if (mounted) {
        setState(() {
          _decision = 'diizinkan';
          _data = next;
        });
      }
      _notice(decision == 'diizinkan'
          ? 'Tamu dicatat masuk.'
          : 'Penolakan akses dicatat.');
      await next;
    } catch (error) {
      _notice('Log tamu gagal disimpan: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordExit(ManualGateEntry entry) async {
    setState(() => _busy = true);
    try {
      await widget.gateway.recordExit(
        profile: widget.profile,
        entryId: entry.id,
      );
      if (!mounted) return;
      final next = _load();
      if (mounted) setState(() => _data = next);
      _notice('Waktu keluar tamu dicatat.');
      await next;
    } catch (error) {
      _notice('Waktu keluar gagal dicatat: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Pencatatan tamu manual')),
        body: FutureBuilder<_ManualGateData>(
          future: _data,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                          'Data gerbang belum dapat dimuat: ${snapshot.error}'),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _reload,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Coba lagi'),
                      ),
                    ],
                  ),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snapshot.data!;
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Catat kunjungan non-QR',
                                style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 8),
                            const Text(
                              'Jangan mencatat atau menahan KTP. Data HP dan plat hanya tersedia untuk security pada layar ini.',
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              key: const Key('manual_guest_name'),
                              controller: _guestName,
                              textCapitalization: TextCapitalization.words,
                              maxLength: 120,
                              decoration:
                                  const InputDecoration(labelText: 'Nama tamu'),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? 'Nama tamu wajib diisi.'
                                      : null,
                            ),
                            const SizedBox(height: 8),
                            TextFormField(
                              key: const Key('manual_guest_phone'),
                              controller: _phone,
                              keyboardType: TextInputType.phone,
                              maxLength: 32,
                              decoration:
                                  const InputDecoration(labelText: 'Nomor HP'),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? 'Nomor HP wajib diisi.'
                                      : null,
                            ),
                            const SizedBox(height: 8),
                            TextFormField(
                              key: const Key('manual_guest_plate'),
                              controller: _plate,
                              textCapitalization: TextCapitalization.characters,
                              maxLength: 24,
                              decoration: const InputDecoration(
                                  labelText: 'Plat kendaraan'),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? 'Plat kendaraan wajib diisi.'
                                      : null,
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              key: const Key('manual_guest_destination'),
                              initialValue: data.destinations
                                      .any((item) => item.id == _destinationId)
                                  ? _destinationId
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                  labelText: 'Tujuan rumah'),
                              items: [
                                for (final destination in data.destinations)
                                  DropdownMenuItem(
                                    value: destination.id,
                                    child: Text(destination.address,
                                        overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) =>
                                      setState(() => _destinationId = value),
                              validator: (value) => value == null
                                  ? 'Tujuan rumah wajib dipilih.'
                                  : null,
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              key: const Key('manual_guest_decision'),
                              initialValue: _decision,
                              decoration: const InputDecoration(
                                  labelText: 'Keputusan akses'),
                              items: const [
                                DropdownMenuItem(
                                    value: 'diizinkan',
                                    child: Text('Diizinkan masuk')),
                                DropdownMenuItem(
                                    value: 'ditolak',
                                    child: Text('Akses ditolak')),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) {
                                      if (value != null) {
                                        setState(() => _decision = value);
                                      }
                                    },
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              key: const Key('submit_manual_guest'),
                              onPressed: _busy || data.destinations.isEmpty
                                  ? null
                                  : _submit,
                              icon: const Icon(Icons.save_outlined),
                              label:
                                  Text(_busy ? 'Menyimpan…' : 'Simpan catatan'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Riwayat tamu manual',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (data.entries.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Belum ada tamu manual yang dicatat.'),
                      ),
                    )
                  else
                    for (final entry in data.entries)
                      _ManualGateEntryCard(
                        entry: entry,
                        busy: _busy,
                        onRecordExit: () => _recordExit(entry),
                      ),
                ],
              ),
            );
          },
        ),
      );
}

class _ManualGateEntryCard extends StatelessWidget {
  const _ManualGateEntryCard({
    required this.entry,
    required this.busy,
    required this.onRecordExit,
  });

  final ManualGateEntry entry;
  final bool busy;
  final VoidCallback onRecordExit;

  @override
  Widget build(BuildContext context) {
    final allowed = entry.decision == 'diizinkan';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(entry.guestName,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                Chip(label: Text(allowed ? 'Diizinkan' : 'Ditolak')),
              ],
            ),
            Text('Tujuan: ${entry.destination}'),
            Text('HP: ${entry.phone}'),
            Text('Plat: ${entry.plate}'),
            Text('Dicatat: ${_formatGateDate(entry.createdAt)}'),
            if (entry.enteredAt != null)
              Text('Masuk: ${_formatGateDate(entry.enteredAt!)}'),
            if (entry.exitedAt != null)
              Text('Keluar: ${_formatGateDate(entry.exitedAt!)}'),
            if (entry.canRecordExit) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: Key('record_guest_exit_${entry.id}'),
                onPressed: busy ? null : onRecordExit,
                icon: const Icon(Icons.logout),
                label: const Text('Catat waktu keluar'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ManualGateData {
  const _ManualGateData({required this.destinations, required this.entries});

  final List<GateDestination> destinations;
  final List<ManualGateEntry> entries;
}

String _formatGateDate(DateTime value) {
  final local = value.toLocal();
  String twoDigits(int part) => part.toString().padLeft(2, '0');
  return '${twoDigits(local.day)}-${twoDigits(local.month)}-${local.year} '
      '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
}
