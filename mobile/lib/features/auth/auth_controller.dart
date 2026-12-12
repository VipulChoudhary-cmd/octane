import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Injected at bootstrap; missing configuration still permits guest discovery.
final supabaseClientProvider = Provider<SupabaseClient?>((ref) => null);
final authSetupErrorProvider = Provider<String?>((ref) => null);
final authControllerProvider =
    StateNotifierProvider<AuthController, AuthViewState>(
      (ref) => AuthController(
        ref.watch(supabaseClientProvider),
        setupError: ref.watch(authSetupErrorProvider),
      ),
    );

class AuthViewState {
  const AuthViewState({this.session, this.loading = false, this.error});
  final Session? session;
  final bool loading;
  final String? error;
  String? get userId => session?.user.id;
}

class SessionRequired implements Exception {
  const SessionRequired();
  @override
  String toString() => 'Please log in again to continue.';
}

class AuthController extends StateNotifier<AuthViewState> {
  AuthController(this._client, {String? setupError})
    : super(
        AuthViewState(session: _client?.auth.currentSession, error: setupError),
      ) {
    _subscription = _client?.auth.onAuthStateChange.listen(
      (event) {
        if (mounted) {
          if (state.userId != event.session?.user.id) _generation++;
          state = AuthViewState(session: event.session);
        }
      },
      onError: (Object error, StackTrace stack) {
        if (mounted) {
          state = AuthViewState(
            session: _client.auth.currentSession,
            error:
                'Session refresh failed. Check your connection and try again.',
          );
        }
      },
    );
    if (state.session?.isExpired == true) unawaited(_restore());
  }

  final SupabaseClient? _client;
  StreamSubscription<AuthState>? _subscription;
  Future<Session?>? _refreshing;
  int _generation = 0;
  int get generation => _generation;

  SupabaseClient get _configuredClient =>
      _client ??
      (throw const AuthException(
        'Login is unavailable. Configure Supabase and restart the app.',
      ));

  Future<void> _restore() async {
    state = AuthViewState(session: state.session, loading: true);
    try {
      final id = state.userId;
      if (id != null) await accessToken(id);
      if (mounted) state = AuthViewState(session: _client?.auth.currentSession);
    } catch (_) {
      if (mounted) {
        state = AuthViewState(
          session: _client?.auth.currentSession,
          error: 'Could not restore your session. Reconnect or log in again.',
        );
      }
    }
  }

  Future<void> login(String email, String password) async {
    state = AuthViewState(session: state.session, loading: true);
    try {
      await _configuredClient.auth.signInWithPassword(
        email: email,
        password: password,
      );
      state = AuthViewState(session: _client?.auth.currentSession);
    } catch (error) {
      state = AuthViewState(
        session: _client?.auth.currentSession,
        error: authError(error),
      );
      rethrow;
    }
  }

  // Some signups may need an immediate password login.
  Future<bool> register(String name, String email, String password) async {
    state = AuthViewState(session: state.session, loading: true);
    try {
      final result = await _configuredClient.auth.signUp(
        email: email,
        password: password,
        data: {'display_name': name},
        emailRedirectTo: EnvConfig.authCallbackUrl,
      );
      if (result.session == null && result.user != null) {
        await login(email, password);
        return state.userId != null;
      }
      state = AuthViewState(session: result.session);
      return result.session != null;
    } catch (error) {
      state = AuthViewState(
        session: _client?.auth.currentSession,
        error: authError(error),
      );
      rethrow;
    }
  }

  Future<void> logout() async {
    _generation++;
    final generation = _generation;
    // Clear account UI immediately, including when the network is unavailable.
    state = const AuthViewState(loading: true);
    try {
      await _client?.auth.signOut(scope: SignOutScope.local);
      if (mounted && generation == _generation) {
        state = AuthViewState(session: _client?.auth.currentSession);
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        state = AuthViewState(
          session: _client?.auth.currentSession,
          error:
              'Logged out locally. The server could not be reached to revoke the session.',
        );
      }
    }
  }

  Future<String> accessToken(String expectedUserId) async {
    final generation = _generation;
    var session = _client?.auth.currentSession;
    if (state.userId != expectedUserId || session?.user.id != expectedUserId) {
      throw const SessionRequired();
    }
    final expiresAt = session!.expiresAt;
    if (session.isExpired ||
        expiresAt == null ||
        expiresAt <= DateTime.now().millisecondsSinceEpoch ~/ 1000 + 30) {
      // Share refresh work; SDK also manages persistence and automatic refresh.
      final refresh =
          _refreshing ??= _configuredClient.auth.refreshSession().then(
            (r) => r.session,
          );
      try {
        session = await refresh;
      } finally {
        if (identical(_refreshing, refresh)) _refreshing = null;
      }
    }
    if (_generation != generation ||
        state.userId != expectedUserId ||
        session == null ||
        session.user.id != expectedUserId ||
        session.isExpired) {
      throw const SessionRequired();
    }
    return session.accessToken;
  }

  Future<void> rejectToken(String token) async {
    // A late 401 from an older request must not sign out a newer session.
    if (_client?.auth.currentSession?.accessToken == token) await logout();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

String authError(Object error) =>
    error is AuthException
        ? (error.code == 'user_already_exists' || error.code == 'email_exists'
            ? 'Unable to register. Check your details or try logging in.'
            : error.message)
        : 'Could not connect. Check your connection and try again.';
