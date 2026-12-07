import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wesbar/status_indicator.dart';

void main() {
  testWidgets(
      'ticket and incident statuses render all known labels and fallbacks',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                for (final status in [
                  'baru',
                  'ditugaskan',
                  'diproses',
                  'selesai',
                  'ditutup',
                  'needs_review',
                ])
                  StatusIndicator.ticket(context, status),
                for (final status in [
                  'aktif',
                  'ditangani',
                  'selesai',
                  'alarm_palsu',
                  'status_baru',
                ])
                  StatusIndicator.incident(context, status),
                StatusIndicator.escalation(context),
              ],
            ),
          ),
        ),
      ),
    ));

    for (final label in [
      'Baru',
      'Ditugaskan',
      'Diproses',
      'Ditutup',
      'Needs Review',
      'Aktif',
      'Ditangani',
      'Alarm palsu',
      'Status Baru',
      'Eskalasi',
    ]) {
      expect(find.text(label), findsOneWidget, reason: 'Expected label $label');
    }
    expect(find.text('Selesai'), findsNWidgets(2));
  });
}
