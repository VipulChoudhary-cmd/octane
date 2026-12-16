import 'package:octane/core/theme/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/auth/auth_controller.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({
    super.key,
    this.register = false,
    this.returnTo = '/profile',
  });
  final bool register;
  final String returnTo;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _visible = false;
  bool _busy = false;
  bool _loginRequired = false;
  String? _error;

  void _finish() {
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go(
        {'/map', '/profile', '/add'}.contains(widget.returnTo)
            ? widget.returnTo
            : '/profile',
      );
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final controller = ref.read(authControllerProvider.notifier);
      if (widget.register) {
        final signedIn = await controller.register(
          _name.text.trim(),
          _email.text.trim(),
          _password.text,
        );
        if (!mounted) return;
        if (!signedIn) {
          _password.clear();
          _confirm.clear();
          setState(() => _loginRequired = true);
          return;
        }
      } else {
        await controller.login(_email.text.trim(), _password.text);
        if (!mounted) return;
      }
      _finish();
    } catch (error) {
      if (mounted) setState(() => _error = authError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    ref.listen(authControllerProvider.select((state) => state.userId), (
      _,
      userId,
    ) {
      if (userId != null && _loginRequired && !_busy) _finish();
    });
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.register ? 'Create account' : 'Log in'),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: AutofillGroup(
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: OctaneBrand(),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.register ? 'Join Octane' : 'Welcome to Octane',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Sign in to report fuel availability and share photo evidence.',
                    ),
                    const SizedBox(height: 24),
                    if (_loginRequired) ...[
                      const Text(
                        'No session was created. Try logging in with your email and password.',
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          if (context.canPop()) {
                            context.pop(false);
                          } else {
                            context.go(
                              '/login?from=${Uri.encodeComponent(widget.returnTo)}',
                            );
                          }
                        },
                        child: const Text('Back to login'),
                      ),
                    ] else ...[
                      if (widget.register) ...[
                        const Text(
                          'Use an email address you control. Octane does not verify email ownership. Automated password recovery may be unavailable.',
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _name,
                          textInputAction: TextInputAction.next,
                          enabled: !_busy,
                          maxLength: 255,
                          decoration: const InputDecoration(
                            labelText: 'Display name',
                          ),
                          autofillHints: const [AutofillHints.nickname],
                          validator:
                              (value) =>
                                  value == null || value.trim().isEmpty
                                      ? 'Enter a display name.'
                                      : null,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _email,
                        textInputAction: TextInputAction.next,
                        enabled: !_busy,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        autocorrect: false,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.mail_outline_rounded),
                          labelText: 'Email',
                        ),
                        validator:
                            (value) =>
                                value == null ||
                                        !RegExp(
                                          r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                        ).hasMatch(value.trim())
                                    ? 'Enter a valid email address.'
                                    : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _password,
                        textInputAction:
                            widget.register
                                ? TextInputAction.next
                                : TextInputAction.done,
                        enabled: !_busy,
                        obscureText: !_visible,
                        autofillHints: [
                          widget.register
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        enableSuggestions: false,
                        autocorrect: false,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          labelText: 'Password',
                          suffixIcon: IconButton(
                            tooltip:
                                _visible ? 'Hide password' : 'Show password',
                            onPressed:
                                () => setState(() => _visible = !_visible),
                            icon: Icon(
                              _visible
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                          ),
                        ),
                        validator:
                            (value) =>
                                value == null || value.isEmpty
                                    ? 'Enter your password.'
                                    : widget.register && value.length < 8
                                    ? 'Use at least 8 characters.'
                                    : null,
                      ),
                      if (widget.register) ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _confirm,
                          enabled: !_busy,
                          obscureText: !_visible,
                          enableSuggestions: false,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Confirm password',
                          ),
                          validator:
                              (value) =>
                                  value != _password.text
                                      ? 'Passwords must match.'
                                      : null,
                        ),
                      ],
                      if (_error ?? state.error case final String message) ...[
                        const SizedBox(height: 16),
                        Notice(message, error: true),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _busy || state.loading ? null : _submit,
                        child:
                            _busy
                                ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                                : Text(widget.register ? 'Register' : 'Log in'),
                      ),
                      TextButton(
                        onPressed:
                            _busy
                                ? null
                                : () async {
                                  if (widget.register) {
                                    if (context.canPop()) {
                                      context.pop(false);
                                    } else {
                                      context.go(
                                        '/login?from=${Uri.encodeComponent(widget.returnTo)}',
                                      );
                                    }
                                  } else {
                                    final result = await context.push<bool>(
                                      '/register?from=${Uri.encodeComponent(widget.returnTo)}',
                                    );
                                    if (result == true && mounted) _finish();
                                  }
                                },
                        child: Text(
                          widget.register
                              ? 'Already have an account? Log in'
                              : 'Create an account',
                        ),
                      ),
                    ],
                    TextButton(
                      onPressed: _busy ? null : () => context.go('/map'),
                      child: const Text('Browse as a guest'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
