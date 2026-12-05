import 'package:flutter_test/flutter_test.dart';
import 'package:humdard/core/format.dart';
import 'package:humdard/data/models.dart';

void main() {
  test('lead fee slabs mirror the server', () {
    expect(leadFeeFor(800), 350);
    expect(leadFeeFor(1500), 350);
    expect(leadFeeFor(1501), 600);
    expect(leadFeeFor(2500), 600);
    expect(leadFeeFor(2501), 1000);
    expect(leadFeeFor(3500), 1000);
  });

  test('Pakistani mobile numbers normalise to E.164', () {
    expect(normalizePkMobile('0300 1234567'), '+923001234567');
    expect(normalizePkMobile('3001234567'), '+923001234567');
    expect(normalizePkMobile('+92 300-1234567'), '+923001234567');
    expect(normalizePkMobile('00923001234567'), '+923001234567');
    expect(normalizePkMobile('042 1234567'), isNull);
    expect(normalizePkMobile('0300123'), isNull);
  });

  test('appointment card parses server JSON', () {
    final a = Appt({
      'id': 7,
      'status': 'CALL_CONFIRMED',
      'lead_fee': 600,
      'agreed_rate': 2000,
      'scheduled_at': '2026-12-06T12:00:00+00:00',
      'patient': {'name': 'Ali Khan', 'phone': '+923001111111'},
      'doctor': {'name': 'Dr Sara'},
      'post': {'area': 'DHA Phase 5', 'city': 'Lahore', 'lat': 31.47, 'lng': 74.41, 'condition_text': 'Back pain'},
      'pending_alert': {'id': 3, 'type': 'ARRIVAL_CHECK'},
      'open_flags': [],
    });
    expect(a.isActive, isTrue);
    expect(a.location, 'DHA Phase 5, Lahore');
    expect(a.lat, 31.47);
    expect(a.pendingAlert!['type'], 'ARRIVAL_CHECK');
    expect(a.scheduledAt!.isUtc, isTrue);
  });
}
