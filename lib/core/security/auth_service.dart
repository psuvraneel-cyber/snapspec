import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class AuthSession {
  final String sessionId;
  final String userId;
  final bool isAnonymous;

  const AuthSession({
    required this.sessionId,
    required this.userId,
    required this.isAnonymous,
  });
}

class AuthService {
  static const _uuid = Uuid();
  static const _sessionKey = 'app_session_id';
  static const _userIdKey = 'app_user_id';

  final FlutterSecureStorage? _storage;
  AuthSession? _currentSession;

  AuthService({FlutterSecureStorage? storage}) : _storage = storage;

  /// Asynchronously loads or provisions a persisted anonymous session using FlutterSecureStorage
  Future<AuthSession> initSession() async {
    if (_currentSession != null) return _currentSession!;

    if (_storage != null) {
      try {
        final existingSessionId = await _storage.read(key: _sessionKey);
        final existingUserId = await _storage.read(key: _userIdKey);

        if (existingSessionId != null && existingUserId != null) {
          _currentSession = AuthSession(
            sessionId: existingSessionId,
            userId: existingUserId,
            isAnonymous: true,
          );
          return _currentSession!;
        }
      } catch (_) {
        // Fallback to fresh session on storage failure
      }
    }

    final session = ensureLocalSession();
    if (_storage != null) {
      try {
        await _storage.write(key: _sessionKey, value: session.sessionId);
        await _storage.write(key: _userIdKey, value: session.userId);
      } catch (_) {
        // Non-blocking fallback
      }
    }
    return session;
  }

  /// Provisions an instant anonymous session on first launch (zero login wall)
  AuthSession ensureLocalSession() {
    _currentSession ??= AuthSession(
      sessionId: _uuid.v4(),
      userId: 'anon_${_uuid.v4()}',
      isAnonymous: true,
    );
    return _currentSession!;
  }
}
