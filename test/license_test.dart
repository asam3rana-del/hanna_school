import 'package:flutter_test/flutter_test.dart';

import 'package:hanna_school/services/license_service.dart';

// Test keys: device 'HF-TEST-ONLY' — 'O' Device ID ke huroof mein nahi, is liye kisi asli device par nahi chalti.
const _schoolKey = 'HF1.eyJ2IjoxLCJhcHAiOiJoYW5uYV9zY2hvb2wiLCJkZXYiOiJIRi1URVNULU9OTFkiLCJneW0iOiJUZXN0IFNjaG9vbCIsInBsYW4iOiJ5ZWFybHkiLCJleHAiOiIyMDk5LTEyLTMxIiwiaXNzIjoiMjAyNi0xMi0xNyJ9.ZTBdQsr51rotrsQufSRY8WPF2EQsz97ZPrx6vh4lYIrbEH6Y9Dfr-a4vWaPQoC-qWW0DWubFNF7ej7h-MQvoCA';
const _fitnessKey = 'HF1.eyJ2IjoxLCJhcHAiOiJoYW5uYV9maXRuZXNzIiwiZGV2IjoiSEYtVEVTVC1PTkxZIiwiZ3ltIjoiVGVzdCBHeW0iLCJwbGFuIjoieWVhcmx5IiwiZXhwIjoiMjA5OS0xMi0zMSIsImlzcyI6IjIwMjYtMTEtMjMifQ.bOqJrzrO7Wx2T1hkFfPbmIFWdqRcMT0kfeW8WCHpmxPIp3wKd2eH2DAKGPUcXJ_V2jjGq_5gRRHFTn5ozt_1DA';
const _otherApp = 'HF1.eyJ2IjoxLCJhcHAiOiJoYW5uYV9wb3MiLCJkZXYiOiJIRi1URVNULU9OTFkiLCJneW0iOiJUZXN0IEd5bSIsInBsYW4iOiJ5ZWFybHkiLCJleHAiOiIyMDk5LTEyLTMxIiwiaXNzIjoiMjAyNi0xMS0yMyJ9.RKuY2WNJkjJSNgXmDzVFl-4xa8uUoMKK4EP9LOUIm9nGoEKQdnD-LPwuopXsLcyLXbgNlKIJpxn2qJ3GqVXhBQ';

LicensePayload _p(String plan, String exp) =>
    LicensePayload(app: 'hanna_school', device: '*', gym: 'G', plan: plan, expiry: exp, issued: '2026-01-01');

void main() {
  test('a key from the Hanna School generator verifies (and only on its device)', () async {
    LicenseService.deviceId = 'HF-TEST-ONLY';
    final p = await LicenseService.verify(_schoolKey);
    expect(p, isNotNull);
    expect(p!.app, 'hanna_school');
    expect(p.gym, 'Test School');
    expect(p.plan, 'yearly');
    LicenseService.deviceId = 'HF-OTHR-DEVC';
    expect(await LicenseService.verify(_schoolKey), isNull);
    LicenseService.deviceId = 'HF-TEST-ONLY';
    final parts = _schoolKey.split('.');
    expect(await LicenseService.verify('${parts[0]}.${parts[1]}.${parts[2].substring(1)}A'), isNull);
  });

  test('keys of other Hanna apps are rejected', () async {
    LicenseService.deviceId = 'HF-TEST-ONLY';
    expect(LicenseService.appCode, 'hanna_school');
    // Hanna Fitness aur Hanna POS ki asli dastakhat wali keys yahan nahi chalti.
    expect(await LicenseService.verify(_fitnessKey), isNull);
    expect(await LicenseService.verify(_otherApp), isNull);
  });

  test('tampered key is rejected', () async {
    LicenseService.deviceId = 'HF-TEST-ONLY';
    final parts = _fitnessKey.split('.');
    final body = parts[1];
    final tampered = '${parts[0]}.${body.substring(0, body.length - 4)}AAAA.${parts[2]}';
    expect(await LicenseService.verify(tampered), isNull);
    expect(await LicenseService.verify('garbage'), isNull);
  });

  test('status: active, expiring, grace, expired, lifetime', () {
    final today = DateTime.utc(2026, 11, 23);
    expect(LicenseService.statusFor(_p('yearly', '2027-11-22'), today).kind, LicenseKind.active);
    expect(LicenseService.statusFor(_p('monthly', '2026-11-28'), today).kind, LicenseKind.expiring);
    expect(LicenseService.statusFor(_p('monthly', '2026-11-21'), today).kind, LicenseKind.grace);
    expect(LicenseService.statusFor(_p('monthly', '2026-11-01'), today).kind, LicenseKind.expired);
    expect(LicenseService.statusFor(_p('monthly', '2026-11-01'), today).blocked, isTrue);
    expect(LicenseService.statusFor(_p('lifetime', '9999-12-31'), today).kind, LicenseKind.active);
  });

  test('trial lasts 14 days, then blocks', () {
    final start = DateTime.utc(2026, 11, 1);
    expect(LicenseService.trialStatus(start, DateTime.utc(2026, 11, 1)).kind, LicenseKind.trial);
    expect(LicenseService.trialStatus(start, DateTime.utc(2026, 11, 14)).kind, LicenseKind.trial);
    expect(LicenseService.trialStatus(start, DateTime.utc(2026, 11, 15)).kind, LicenseKind.expired);
  });

  test('device id from hardware is stable, per app, and readable', () {
    final a = LicenseService.idFromHardware('a1b2c3d4e5f60708');
    expect(a, LicenseService.idFromHardware('A1B2C3D4E5F60708 '));
    expect(a, matches(RegExp(r'^HF-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$')));
    expect(a == LicenseService.idFromHardware('a1b2c3d4e5f60709'), isFalse);
    expect(LicenseService.planLabel('trial'), '14-day trial');
    expect(LicenseService.planLabel('demo'), 'Free demo');
  });
}
