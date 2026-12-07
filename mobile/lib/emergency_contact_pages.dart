import 'package:flutter/material.dart';

import 'emergency_contact_repository.dart';
import 'm0_repository.dart';

class EmergencyContactManagementPage extends StatefulWidget {
  const EmergencyContactManagementPage({
    super.key,
    required this.profile,
    required this.gateway,
  });

  final ResidentProfile profile;
  final EmergencyContactManagementGateway gateway;

  @override
  State<EmergencyContactManagementPage> createState() =>
      _EmergencyContactManagementPageState();
}

class _EmergencyContactManagementPageState
    extends State<EmergencyContactManagementPage> {
  late Future<List<ManagedEmergencyContact>> _contacts;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _contacts = widget.gateway.contacts(widget.profile);
  }

  void _reload() {
    setState(() {
      _contacts = widget.gateway.contacts(widget.profile);
    });
  }

  Future<void> _edit([ManagedEmergencyContact? contact]) async {
    final draft = await showDialog<_EmergencyContactDraft>(
      context: context,
      builder: (_) => _EmergencyContactEditor(contact: contact),
    );
    if (draft == null || !mounted) return;

    setState(() => _saving = true);
    try {
      await widget.gateway.save(
        profile: widget.profile,
        contactId: contact?.id,
        name: draft.name,
        phone: draft.phone,
        type: draft.type,
      );
      if (!mounted) return;
      _reload();
      _notice(contact == null
          ? 'Kontak berhasil ditambahkan.'
          : 'Kontak berhasil diperbarui.');
    } catch (error) {
      if (mounted) _notice('Kontak gagal disimpan: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleActive(ManagedEmergencyContact contact) async {
    final nextActive = !contact.active;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(nextActive ? 'Aktifkan kontak?' : 'Nonaktifkan kontak?'),
        content: Text(
          nextActive
              ? '${contact.name} akan tampil sebagai kontak aktif.'
              : '${contact.name} tidak akan tampil kepada warga.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('emergency_contact_confirm_toggle'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(nextActive ? 'Aktifkan' : 'Nonaktifkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await widget.gateway.setActive(
        profile: widget.profile,
        contactId: contact.id,
        active: nextActive,
      );
      if (!mounted) return;
      _reload();
      _notice(nextActive ? 'Kontak diaktifkan.' : 'Kontak dinonaktifkan.');
    } catch (error) {
      if (mounted) _notice('Status kontak gagal diubah: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _add() {
    _edit();
  }

  void _editExisting(ManagedEmergencyContact contact) {
    _edit(contact);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Kontak darurat RT'),
          actions: [
            IconButton(
              tooltip: 'Muat ulang kontak',
              onPressed: _saving ? null : _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: _EmergencyContactList(
              contacts: _contacts,
              saving: _saving,
              onRetry: _reload,
              onAdd: _add,
              onEdit: _editExisting,
              onToggleActive: _toggleActive,
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('emergency_contact_add'),
          onPressed: _saving ? null : _add,
          icon: const Icon(Icons.add),
          label: const Text('Tambah kontak'),
        ),
      );
}

class _EmergencyContactList extends StatelessWidget {
  const _EmergencyContactList({
    required this.contacts,
    required this.saving,
    required this.onRetry,
    required this.onAdd,
    required this.onEdit,
    required this.onToggleActive,
  });

  final Future<List<ManagedEmergencyContact>> contacts;
  final bool saving;
  final VoidCallback onRetry;
  final VoidCallback onAdd;
  final ValueChanged<ManagedEmergencyContact> onEdit;
  final ValueChanged<ManagedEmergencyContact> onToggleActive;

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<ManagedEmergencyContact>>(
        future: contacts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 24),
                    const SizedBox(height: 12),
                    const Text('Kontak darurat belum dapat dimuat.'),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const Key('emergency_contacts_retry'),
                      onPressed: onRetry,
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
          final contacts = snapshot.data!;
          if (contacts.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.call_outlined, size: 24),
                    const SizedBox(height: 12),
                    const Text('Belum ada kontak untuk RT ini.'),
                    const SizedBox(height: 8),
                    const Text(
                      'Tambahkan kontak resmi yang sudah dikonfirmasi.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const Key('emergency_contact_add_empty'),
                      onPressed: saving ? null : onAdd,
                      icon: const Icon(Icons.add),
                      label: const Text('Tambah kontak'),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            itemCount: contacts.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) => _contactCard(contacts[index]),
          );
        },
      );

  Widget _contactCard(ManagedEmergencyContact contact) => Card(
        child: ListTile(
          leading: Icon(
            contact.active ? Icons.call_outlined : Icons.call_end,
          ),
          title: Text(contact.name),
          subtitle: Text(
            '${contact.phone}\n${_typeLabel(contact.type)} · '
            '${contact.active ? 'Aktif' : 'Nonaktif'}',
          ),
          isThreeLine: true,
          trailing: PopupMenuButton<_EmergencyContactAction>(
            tooltip: 'Aksi untuk ${contact.name}',
            enabled: !saving,
            onSelected: (action) {
              switch (action) {
                case _EmergencyContactAction.edit:
                  onEdit(contact);
                case _EmergencyContactAction.toggleActive:
                  onToggleActive(contact);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: _EmergencyContactAction.edit,
                child: Text('Ubah'),
              ),
              PopupMenuItem(
                value: _EmergencyContactAction.toggleActive,
                child: Text(contact.active ? 'Nonaktifkan' : 'Aktifkan'),
              ),
            ],
          ),
        ),
      );

  String _typeLabel(String? type) => switch (type) {
        'keamanan' => 'Keamanan',
        'kebakaran' => 'Kebakaran',
        'medis' => 'Medis',
        'lainnya' => 'Lainnya',
        _ => 'Umum',
      };
}

enum _EmergencyContactAction { edit, toggleActive }

class _EmergencyContactEditor extends StatefulWidget {
  const _EmergencyContactEditor({this.contact});

  final ManagedEmergencyContact? contact;

  @override
  State<_EmergencyContactEditor> createState() =>
      _EmergencyContactEditorState();
}

class _EmergencyContactEditorState extends State<_EmergencyContactEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  String? _type;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.contact?.name ?? '');
    _phone = TextEditingController(text: widget.contact?.phone ?? '');
    _type = widget.contact?.type;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(_EmergencyContactDraft(
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      type: _type,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.contact == null ? 'Tambah kontak' : 'Ubah kontak'),
        content: SizedBox(
          width: 440,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    key: const Key('emergency_contact_name'),
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Nama'),
                    textCapitalization: TextCapitalization.words,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Nama wajib diisi.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('emergency_contact_phone'),
                    controller: _phone,
                    decoration:
                        const InputDecoration(labelText: 'Nomor telepon'),
                    keyboardType: TextInputType.phone,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Nomor telepon wajib diisi.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: const Key('emergency_contact_type'),
                    initialValue: _type ?? '',
                    decoration:
                        const InputDecoration(labelText: 'Jenis kontak'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('Umum')),
                      DropdownMenuItem(
                          value: 'keamanan', child: Text('Keamanan')),
                      DropdownMenuItem(
                          value: 'kebakaran', child: Text('Kebakaran')),
                      DropdownMenuItem(value: 'medis', child: Text('Medis')),
                      DropdownMenuItem(
                          value: 'lainnya', child: Text('Lainnya')),
                    ],
                    onChanged: (value) => setState(
                      () =>
                          _type = value == null || value.isEmpty ? null : value,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('emergency_contact_save'),
            onPressed: _submit,
            child: const Text('Simpan'),
          ),
        ],
      );
}

class _EmergencyContactDraft {
  const _EmergencyContactDraft({
    required this.name,
    required this.phone,
    this.type,
  });

  final String name;
  final String phone;
  final String? type;
}
