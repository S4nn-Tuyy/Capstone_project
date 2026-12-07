import 'package:flutter/material.dart';

import '../ticket_repository.dart';

class TicketSlaSummary extends StatelessWidget {
  const TicketSlaSummary({
    super.key,
    required this.ticket,
    required this.formatDate,
  });

  final ResidentTicket ticket;
  final String Function(DateTime) formatDate;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tenggat tiket',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            _TicketDeadlineRow(
              label: 'Respons',
              deadline: ticket.responseDueAt,
              recordedAt: ticket.respondedAt,
              formatDate: formatDate,
            ),
            const SizedBox(height: 12),
            _TicketDeadlineRow(
              label: 'Penyelesaian',
              deadline: ticket.completionDueAt,
              recordedAt: ticket.completedAt,
              formatDate: formatDate,
            ),
          ],
        ),
      );
}

class _TicketDeadlineRow extends StatelessWidget {
  const _TicketDeadlineRow({
    required this.label,
    required this.deadline,
    required this.recordedAt,
    required this.formatDate,
  });

  final String label;
  final DateTime? deadline;
  final DateTime? recordedAt;
  final String Function(DateTime) formatDate;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.schedule_outlined, size: 20, color: colors.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 2),
              Text(deadline == null
                  ? 'Tenggat belum ditetapkan'
                  : 'Batas: ${formatDate(deadline!)}'),
              if (recordedAt != null) ...[
                const SizedBox(height: 2),
                Text('Tercatat: ${formatDate(recordedAt!)}'),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
