import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'm0_repository.dart';
import 'ticket_repository.dart';
import 'ticket_sla_repository.dart';
import 'widgets/panic_layout.dart';

class TicketSlaManagementPage extends StatefulWidget {
  const TicketSlaManagementPage({
    super.key,
    required this.profile,
    required this.gateway,
  });

  final ResidentProfile profile;
  final TicketSlaGateway gateway;

  @override
  State<TicketSlaManagementPage> createState() =>
      _TicketSlaManagementPageState();
}

class _TicketSlaManagementPageState extends State<TicketSlaManagementPage> {
  late Future<List<TicketSlaRule>> _rules;

  @override
  void initState() {
    super.initState();
    _rules = widget.gateway.rules(widget.profile);
  }

  void _refresh() {
    setState(() {
      _rules = widget.gateway.rules(widget.profile);
    });
  }

  Future<void> _edit([TicketSlaRule? rule]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _TicketSlaRuleDialog(
        profile: widget.profile,
        gateway: widget.gateway,
        rule: rule,
      ),
    );
    if (saved == true && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Aturan SLA tiket'),
          actions: [
            IconButton(
              key: const Key('refresh_ticket_sla'),
              tooltip: 'Muat ulang aturan SLA',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: FutureBuilder<List<TicketSlaRule>>(
              future: _rules,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: EmptyState(
                      icon: Icons.error_outline,
                      text: 'Aturan SLA belum dapat dimuat.',
                      isError: true,
                      actionLabel: 'Coba lagi',
                      actionKey: const Key('retry_ticket_sla'),
                      onAction: _refresh,
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(
                    child: PanicListLoading(label: 'Memuat aturan SLA'),
                  );
                }

                final rules = snapshot.data!;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  children: [
                    const _SlaInformationCard(),
                    if (rules.isEmpty) ...[
                      const SizedBox(height: 16),
                      EmptyState(
                        icon: Icons.rule_folder_outlined,
                        text: 'Belum ada aturan SLA. Tenggat penyelesaian '
                            'tetap kosong sampai aturan disepakati dan '
                            'ditambahkan admin.',
                        actionLabel: 'Tambah aturan',
                        actionKey: const Key('ticket_sla_add_empty'),
                        onAction: _edit,
                      ),
                    ] else ...[
                      const SizedBox(height: 8),
                      for (final rule in rules)
                        _TicketSlaRuleCard(
                          key: Key('sla_rule_${rule.id}'),
                          rule: rule,
                          onEdit: () => _edit(rule),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('ticket_sla_add'),
          onPressed: _edit,
          icon: const Icon(Icons.add),
          label: const Text('Tambah aturan'),
        ),
      );
}

class _SlaInformationCard extends StatelessWidget {
  const _SlaInformationCard();

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Masukkan nilai SLA yang sudah disepakati. Aturan hanya '
                  'berlaku untuk tiket baru; tenggat tiket lama tidak '
                  'berubah. Target respons dibatasi maksimal 2.880 menit '
                  '(48 jam).',
                ),
              ),
            ],
          ),
        ),
      );
}

class _TicketSlaRuleCard extends StatelessWidget {
  const _TicketSlaRuleCard({
    super.key,
    required this.rule,
    required this.onEdit,
  });

  final TicketSlaRule rule;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final category = TicketCategories.labels[rule.category] ?? rule.category;
    final priority = TicketSlaValues.priorities[rule.priority] ?? rule.priority;
    final level = TicketSlaValues.levels[rule.level] ?? rule.level;

    return Card(
      child: ListTile(
        title: Text('$category · $priority · $level'),
        subtitle: Text(
          'Respons: ${_formatMinutes(rule.responseMinutes)}\n'
          'Selesai: ${_formatMinutes(rule.completionMinutes)}',
        ),
        isThreeLine: true,
        trailing: IconButton(
          key: Key('edit_sla_rule_${rule.id}'),
          tooltip: 'Ubah aturan $category · $priority · $level',
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined),
        ),
      ),
    );
  }

  String _formatMinutes(int minutes) {
    if (minutes % (24 * 60) == 0) return '${minutes ~/ (24 * 60)} hari';
    if (minutes % 60 == 0) return '${minutes ~/ 60} jam';
    return '$minutes menit';
  }
}

class _TicketSlaRuleDialog extends StatefulWidget {
  const _TicketSlaRuleDialog({
    required this.profile,
    required this.gateway,
    this.rule,
  });

  final ResidentProfile profile;
  final TicketSlaGateway gateway;
  final TicketSlaRule? rule;

  @override
  State<_TicketSlaRuleDialog> createState() => _TicketSlaRuleDialogState();
}

class _TicketSlaRuleDialogState extends State<_TicketSlaRuleDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _responseMinutes;
  late final TextEditingController _completionMinutes;
  String? _category;
  String? _priority;
  String? _level;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _category = rule?.category;
    _priority = rule?.priority;
    _level = rule?.level;
    _responseMinutes = TextEditingController(
      text: rule?.responseMinutes.toString() ?? '',
    );
    _completionMinutes = TextEditingController(
      text: rule?.completionMinutes.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _responseMinutes.dispose();
    _completionMinutes.dispose();
    super.dispose();
  }

  String? _validateMinutes(String? value, {bool response = false}) {
    final minutes = int.tryParse(value?.trim() ?? '');
    if (minutes == null || minutes <= 0) {
      return 'Masukkan jumlah menit lebih dari 0.';
    }
    if (response && minutes > TicketSlaValues.maxResponseMinutes) {
      return 'Maksimal 2.880 menit (48 jam).';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.gateway.saveRule(
        profile: widget.profile,
        id: widget.rule?.id,
        category: _category!,
        priority: _priority!,
        level: _level!,
        responseMinutes: int.parse(_responseMinutes.text),
        completionMinutes: int.parse(_completionMinutes.text),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _errorMessage(Object error) {
    if (error is PostgrestException && error.code == '23505') {
      return 'Aturan untuk kategori, prioritas, dan level itu sudah ada.';
    }
    return 'Aturan belum dapat disimpan. Periksa koneksi atau akses admin, '
        'lalu coba lagi.';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title:
            Text(widget.rule == null ? 'Tambah aturan SLA' : 'Ubah aturan SLA'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    key: const Key('sla_category'),
                    initialValue: _category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Kategori'),
                    items: [
                      for (final entry in TicketCategories.labels.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                    validator: (value) =>
                        value == null ? 'Pilih kategori.' : null,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _category = value),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: const Key('sla_priority'),
                    initialValue: _priority,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Prioritas'),
                    items: [
                      for (final entry in TicketSlaValues.priorities.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                    validator: (value) =>
                        value == null ? 'Pilih prioritas.' : null,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _priority = value),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: const Key('sla_level'),
                    initialValue: _level,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Level'),
                    items: [
                      for (final entry in TicketSlaValues.levels.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                    validator: (value) => value == null ? 'Pilih level.' : null,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _level = value),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('sla_response_minutes'),
                    controller: _responseMinutes,
                    decoration: const InputDecoration(
                      labelText: 'Target respons (menit)',
                    ),
                    keyboardType: TextInputType.number,
                    validator: (value) =>
                        _validateMinutes(value, response: true),
                    enabled: !_saving,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('sla_completion_minutes'),
                    controller: _completionMinutes,
                    decoration: const InputDecoration(
                      labelText: 'Target penyelesaian (menit)',
                    ),
                    keyboardType: TextInputType.number,
                    validator: _validateMinutes,
                    enabled: !_saving,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('ticket_sla_save'),
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Simpan'),
          ),
        ],
      );
}
