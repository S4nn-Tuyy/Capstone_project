import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_theme.dart';

class PanicType {
  const PanicType(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;
}

/// Presentation-only layout; state and actions remain with the owning page.
class PanicLayout extends StatelessWidget {
  const PanicLayout({
    super.key,
    required this.name,
    required this.address,
    required this.types,
    required this.selectedType,
    required this.onTypeChanged,
    required this.practiceMode,
    required this.onPracticeChanged,
    required this.onSos,
    required this.countdownSeconds,
    required this.onCancelCountdown,
    required this.sending,
    required this.activeIncidents,
    required this.incidentHistory,
    required this.incomingAlerts,
    required this.contacts,
    this.online = true,
  });

  final String name;
  final String address;
  final List<PanicType> types;
  final String selectedType;
  final ValueChanged<String>? onTypeChanged;
  final bool practiceMode;
  final ValueChanged<bool>? onPracticeChanged;
  final VoidCallback? onSos;
  final int countdownSeconds;
  final VoidCallback onCancelCountdown;
  final bool sending;
  final Widget activeIncidents;
  final Widget incidentHistory;
  final Widget incomingAlerts;
  final Widget contacts;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final motionDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _Header(name: name, address: address, online: online),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<bool>(
                          showSelectedIcon: false,
                          style: SegmentedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 12,
                            ),
                          ),
                          segments: const [
                            ButtonSegment(
                              value: false,
                              label: Text('Darurat'),
                              icon: Icon(Icons.warning_amber_rounded, size: 18),
                            ),
                            ButtonSegment(
                              value: true,
                              label: Text('Latihan'),
                              icon: Icon(Icons.school_outlined, size: 18),
                            ),
                          ],
                          selected: {practiceMode},
                          onSelectionChanged: onPracticeChanged == null
                              ? null
                              : (selection) {
                                  if (selection.isNotEmpty) {
                                    onPracticeChanged!(selection.first);
                                  }
                                },
                        ),
                      ),
                      AnimatedSize(
                        duration: motionDuration,
                        curve: Curves.easeInOut,
                        child: practiceMode
                            ? Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: _PracticeNotice(
                                  key: const Key('training_mode_notice'),
                                  textTheme: textTheme,
                                  colorScheme: colorScheme,
                                ),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Jenis keadaan darurat',
                        style: textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          const gap = 8.0;
                          final columns =
                              math.min(4, math.max(1, types.length));
                          final tileWidth =
                              (constraints.maxWidth - gap * (columns - 1)) /
                                  columns;

                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (final type in types)
                                SizedBox(
                                  width: tileWidth,
                                  child: _TypeTile(
                                    type: type,
                                    selected: type.id == selectedType,
                                    onTap: onTypeChanged == null
                                        ? null
                                        : () => onTypeChanged!(type.id),
                                    duration: motionDuration,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      if (countdownSeconds > 0)
                        _CountdownNotice(
                          seconds: countdownSeconds,
                          practice: practiceMode,
                          onCancel: onCancelCountdown,
                        )
                      else
                        Center(
                          child: _SosButton(
                            practice: practiceMode,
                            sending: sending,
                            onPressed: onSos,
                          ),
                        ),
                      const SizedBox(height: 8),
                      Center(
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          children: [
                            Icon(
                              Icons.timer_outlined,
                              size: 18,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            Text(
                              countdownSeconds > 0
                                  ? 'Tekan batalkan jika tidak ingin mengirim alert.'
                                  : 'Hitung mundur 3 detik, bisa dibatalkan.',
                              textAlign: TextAlign.center,
                              style: textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Insiden aktif saya',
                icon: Icons.report_outlined,
                urgent: true,
                child: activeIncidents,
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'Alert untuk saya',
                icon: Icons.notifications_active_outlined,
                child: incomingAlerts,
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'Riwayat insiden saya',
                icon: Icons.history,
                child: incidentHistory,
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'Kontak darurat',
                icon: Icons.call_outlined,
                child: contacts,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.address,
    required this.online,
  });

  final String name;
  final String address;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final nameInitial =
        name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final badgeBackground = online
        ? colorScheme.onPrimary.withValues(alpha: 0.16)
        : colorScheme.secondaryContainer;
    final badgeForeground =
        online ? colorScheme.onPrimary : colorScheme.onSecondaryContainer;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colorScheme.primary,
            Color.lerp(colorScheme.primary, colorScheme.scrim, 0.3)!,
          ],
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: colorScheme.onPrimary.withValues(alpha: 0.18),
            child: Text(
              nameInitial,
              style: textTheme.titleLarge?.copyWith(
                color: colorScheme.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Halo, $name',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleLarge?.copyWith(
                    color: colorScheme.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 18,
                      color: colorScheme.onPrimary.withValues(alpha: 0.9),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onPrimary.withValues(alpha: 0.92),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            label:
                online ? 'Status koneksi: online' : 'Status koneksi: offline',
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: badgeBackground,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    online ? Icons.wifi : Icons.wifi_off,
                    size: 18,
                    color: badgeForeground,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    online ? 'Online' : 'Offline',
                    style: textTheme.labelMedium?.copyWith(
                      color: badgeForeground,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PracticeNotice extends StatelessWidget {
  const _PracticeNotice({
    super.key,
    required this.textTheme,
    required this.colorScheme,
  });

  final TextTheme textTheme;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline,
              size: 18,
              color: colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Mode latihan: tidak ada insiden yang disimpan dan tidak ada '
                'penerima yang diberi tahu.',
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      );
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.type,
    required this.selected,
    required this.onTap,
    required this.duration,
  });

  final PanicType type;
  final bool selected;
  final VoidCallback? onTap;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: type.label,
      onTap: onTap,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: duration,
        decoration: BoxDecoration(
          color: selected ? colorScheme.primaryContainer : colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? colorScheme.primary : colorScheme.outline,
            width: selected ? 2 : 1,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    type.icon,
                    size: 24,
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    type.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: selected
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountdownNotice extends StatelessWidget {
  const _CountdownNotice({
    required this.seconds,
    required this.practice,
    required this.onCancel,
  });

  final int seconds;
  final bool practice;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final background =
        practice ? colorScheme.secondaryContainer : colorScheme.errorContainer;
    final foreground = practice
        ? colorScheme.onSecondaryContainer
        : colorScheme.onErrorContainer;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              practice
                  ? 'Latihan dimulai dalam $seconds detik'
                  : 'Alert dikirim dalam $seconds detik',
              textAlign: TextAlign.center,
              style: textTheme.titleMedium?.copyWith(color: foreground),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('cancel_panic_countdown'),
            onPressed: onCancel,
            icon: const Icon(Icons.close),
            label: Text(practice ? 'Batalkan latihan' : 'Batalkan alert'),
          ),
        ],
      ),
    );
  }
}

class _SosButton extends StatelessWidget {
  const _SosButton({
    required this.practice,
    required this.sending,
    required this.onPressed,
  });

  final bool practice;
  final bool sending;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = practice ? colorScheme.primary : colorScheme.error;
    final foreground = practice ? colorScheme.onPrimary : colorScheme.onError;

    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      label: practice
          ? 'Mulai latihan minta bantuan'
          : 'Minta bantuan darurat. Hitung mundur 3 detik.',
      child: Container(
        width: 184,
        height: 184,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.3, -0.4),
            colors: [
              Color.lerp(color, colorScheme.surface, 0.16)!,
              color,
              Color.lerp(color, colorScheme.scrim, 0.25)!,
            ],
            stops: const [0, 0.55, 1],
          ),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.28),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const Key('panic_button'),
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (sending)
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: CircularProgressIndicator(color: foreground),
                    )
                  else
                    Text(
                      'SOS',
                      textScaler: const TextScaler.linear(1),
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 46,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      sending
                          ? 'MENGIRIM…'
                          : practice
                              ? 'LATIHAN'
                              : 'MINTA BANTUAN',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.urgent = false,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final iconColor = urgent ? colorScheme.error : colorScheme.primary;
    final iconBackground =
        urgent ? colorScheme.errorContainer : colorScheme.primaryContainer;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: iconBackground,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 24, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: textTheme.titleMedium)),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
    this.actionKey,
    this.isError = false,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground =
        isError ? colorScheme.error : colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 24, color: foreground),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
        if (actionLabel != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: actionKey,
            onPressed: onAction,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(actionLabel!),
          ),
        ],
      ],
    );
  }
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => EmptyState(
        icon: Icons.info_outline,
        text: text,
      );
}

class PanicListLoading extends StatelessWidget {
  const PanicListLoading({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        label: label,
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
        ),
      );
}

class IncidentCard extends StatelessWidget {
  const IncidentCard({
    super.key,
    required this.typeLabel,
    required this.statusLabel,
    required this.location,
    required this.createdAt,
    required this.stage,
    this.escalated = false,
    this.note,
  });

  final String typeLabel;
  final String statusLabel;
  final String location;
  final String createdAt;
  final int stage;
  final bool escalated;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final statusColor = _statusColor(context);
    final statusBackground = statusColor.withValues(alpha: 0.12);
    final escalatedColor =
        Theme.of(context).extension<StatusColors>()?.escalated ??
            colorScheme.error;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.error.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                typeLabel,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              _Pill(
                text: statusLabel,
                icon: Icons.warning_amber_rounded,
                background: statusBackground,
                foreground: statusColor,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(location, style: textTheme.bodyMedium),
          const SizedBox(height: 4),
          Text(
            createdAt,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (escalated) ...[
            const SizedBox(height: 12),
            _Pill(
              text: 'Eskalasi',
              icon: Icons.notifications_active_outlined,
              background: escalatedColor.withValues(alpha: 0.12),
              foreground: escalatedColor,
            ),
          ],
          const SizedBox(height: 12),
          _Stepper(stage: stage),
          if (note != null) ...[
            const SizedBox(height: 8),
            Text(note!, style: textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }

  Color _statusColor(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).extension<StatusColors>();

    return switch (statusLabel.toLowerCase()) {
      'selesai' => colors?.done ?? colorScheme.primary,
      'ditangani' => colors?.progress ?? colorScheme.primary,
      _ => colorScheme.error,
    };
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.text,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final String text;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: foreground),
            const SizedBox(width: 4),
            Text(
              text,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      );
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.stage});

  final int stage;

  static const labels = ['Terkirim', 'Ditanggapi', 'Selesai'];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < labels.length; index++) ...[
          if (index > 0)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Container(
                  height: 2,
                  color: index <= stage
                      ? colorScheme.primary
                      : colorScheme.outline,
                ),
              ),
            ),
          Semantics(
            label: '${labels[index]}, '
                '${index <= stage ? 'tercapai' : 'belum'}',
            excludeSemantics: true,
            child: SizedBox(
              width: 72,
              child: Column(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: index <= stage
                          ? colorScheme.primary
                          : colorScheme.surface,
                      border: Border.all(
                        color: index <= stage
                            ? colorScheme.primary
                            : colorScheme.outline,
                        width: 2,
                      ),
                    ),
                    child: index <= stage
                        ? Icon(Icons.check,
                            size: 18, color: colorScheme.onPrimary)
                        : null,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    labels[index],
                    textAlign: TextAlign.center,
                    style: textTheme.labelMedium?.copyWith(
                      color: index <= stage
                          ? colorScheme.onSurface
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class ContactTile extends StatelessWidget {
  const ContactTile({
    super.key,
    required this.name,
    required this.role,
    required this.onCall,
  });

  final String name;
  final String role;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
        title: Text(name),
        subtitle: Text(role),
        trailing: IconButton.filled(
          tooltip: 'Telepon $name',
          onPressed: onCall,
          icon: const Icon(Icons.call),
        ),
      );
}

class WesbarNavBar extends StatelessWidget {
  const WesbarNavBar({super.key, required this.index, required this.onTap});

  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => NavigationBar(
        selectedIndex: index,
        onDestinationSelected: onTap,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.sos_outlined),
            selectedIcon: Icon(Icons.sos),
            label: 'Darurat',
          ),
          NavigationDestination(
            icon: Icon(Icons.campaign_outlined),
            selectedIcon: Icon(Icons.campaign),
            label: 'Pengumuman',
          ),
          NavigationDestination(
            icon: Icon(Icons.confirmation_number_outlined),
            selectedIcon: Icon(Icons.confirmation_number),
            label: 'Tiket',
          ),
          NavigationDestination(
            icon: Icon(Icons.qr_code_2_outlined),
            selectedIcon: Icon(Icons.qr_code_2),
            label: 'Tamu',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profil',
          ),
        ],
      );
}
