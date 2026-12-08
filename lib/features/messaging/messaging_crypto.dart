/// Boundary for end-to-end encrypted messaging.
///
/// The app does NOT implement cryptography itself. A production adapter must wrap an established,
/// maintained protocol implementation (see docs/messaging/PHASE_A_EVALUATION.md) behind this interface.
/// Until such an adapter is installed, [UnavailableMessagingCrypto] is used and the UI shows that
/// messaging is OFF — it never displays "encrypted", "verified" or "delivered" it cannot prove.
enum SecurityState { unavailable, encrypted, identityChanged }

abstract class MessagingCrypto {
  SecurityState get state;
  String get explanation;
  Future<void> send({required String conversationId, required String plaintext});
}

class MessagingUnavailable implements Exception {
  MessagingUnavailable(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

class UnavailableMessagingCrypto implements MessagingCrypto {
  const UnavailableMessagingCrypto();
  @override
  SecurityState get state => SecurityState.unavailable;
  @override
  String get explanation =>
      'End-to-end encrypted messaging is not active in this build. No messages are sent or stored until a verified '
      'cryptographic implementation, device key storage and the delivery service are installed.';
  @override
  Future<void> send({required String conversationId, required String plaintext}) =>
      throw MessagingUnavailable(explanation);
}
