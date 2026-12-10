import 'package:octane/features/auth/auth_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Session testSession([String id = 'test-user', String token = 'test-token']) =>
    Session(
      accessToken: token,
      refreshToken: 'test-refresh',
      tokenType: 'bearer',
      expiresIn: 3600,
      user: User(
        id: id,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-12-10T00:00:00Z',
        email: 'student@example.test',
      ),
    );

class FakeAuthController extends AuthController {
  FakeAuthController({Session? session}) : super(null) {
    state = AuthViewState(session: session);
  }
  int rejectedTokens = 0;
  bool confirmationRequired = false;
  void setSession(Session? session) => state = AuthViewState(session: session);
  @override
  Future<String> accessToken(String expectedUserId) async {
    if (state.userId != expectedUserId) throw const SessionRequired();
    return state.session!.accessToken;
  }

  @override
  Future<void> rejectToken(String token) async {
    rejectedTokens++;
    setSession(null);
  }

  @override
  Future<void> login(String email, String password) async =>
      setSession(testSession());
  @override
  Future<bool> register(String name, String email, String password) async {
    if (confirmationRequired) return false;
    setSession(testSession());
    return true;
  }

  @override
  Future<void> logout() async => setSession(null);
}
