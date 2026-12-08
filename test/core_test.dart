import 'package:flutter_test/flutter_test.dart';
import 'package:omnicampus/core/errors/app_exception.dart';
import 'package:omnicampus/core/utils/ids.dart';
import 'package:omnicampus/features/messaging/messaging_crypto.dart';
import 'package:omnicampus/features/universities/tenant.dart';

void main() {
  test('newUuid is a v4 uuid and unique', () {
    final a = newUuid(), b = newUuid();
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(a), isTrue);
    expect(a, isNot(b));
  });
  test('AppException maps unknown errors to a safe message', () {
    expect(AppException.from(StateError('secret internals')).message, isNot(contains('secret')));
  });
  test('messaging refuses to send and never claims encryption without an adapter', () async {
    const c = UnavailableMessagingCrypto();
    expect(c.state, SecurityState.unavailable);
    expect(() => c.send(conversationId: 'x', plaintext: 'hi'), throwsA(isA<MessagingUnavailable>()));
  });
  test('parseHex validates colours and falls back', () {
    expect(parseHex('#10B981').value, 0xFF10B981);
    expect(parseHex('red').value, 0xFF4F46E5);
    expect(parseRole('university_admin'), Role.universityAdmin);
    expect(parseRole('anything'), Role.student);
  });
}
