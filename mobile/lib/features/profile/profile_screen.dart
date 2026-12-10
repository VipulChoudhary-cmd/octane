import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/core/network/api_endpoints.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';

final contributionStatsProvider =
    FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
      final id = ref.watch(authControllerProvider.select((s) => s.userId));
      ref.watch(discoveryRevisionProvider);
      if (id == null) return null;
      return (await ref
          .watch(apiClientProvider)
          .get<Map<String, dynamic>>(
            '${ApiEndpoints.userMe}/stats',
            userId: id,
          )).data;
    });

final currentProfileProvider =
    FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
      final userId = ref.watch(
        authControllerProvider.select((state) => state.userId),
      );
      if (userId == null) return null;
      final response = await ref
          .watch(apiClientProvider)
          .get<Map<String, dynamic>>(ApiEndpoints.userMe, userId: userId);
      return response.data;
    });

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _editName(
    BuildContext context,
    WidgetRef ref,
    String name,
    String userId,
  ) async {
    final value = await showDialog<String>(
      context: context,
      builder: (context) => _DisplayNameDialog(name: name),
    );
    if (value == null || !context.mounted) return;
    try {
      await ref
          .read(apiClientProvider)
          .patch(
            ApiEndpoints.userMe,
            userId: userId,
            data: {'display_name': value},
          );
      ref.invalidate(currentProfileProvider);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not update your name. Reconnect and try again.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final profile = ref.watch(currentProfileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(currentProfileProvider);
          ref.invalidate(contributionStatsProvider);
          try {
            await Future.wait([
              ref.read(currentProfileProvider.future),
              ref.read(contributionStatsProvider.future),
            ]);
          } catch (_) {
            // Each provider renders its own recoverable error state.
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const Icon(Icons.account_circle, size: 80),
            const SizedBox(height: 24),
            if (auth.userId == null) ...[
              const Text('Browse stations as a guest. Log in to contribute.'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: auth.loading ? null : () => context.push('/login'),
                child: const Text('Log in'),
              ),
              OutlinedButton(
                onPressed:
                    auth.loading ? null : () => context.push('/register'),
                child: const Text('Register'),
              ),
            ] else ...[
              Text(auth.loading ? 'Restoring session…' : 'Signed in'),
              profile.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (_, __) => Column(
                      children: [
                        const Text(
                          'Your profile could not be loaded. Check your connection and backend configuration.',
                        ),
                        TextButton(
                          onPressed:
                              () => ref.invalidate(currentProfileProvider),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                data:
                    (data) => Column(
                      children: [
                        ListTile(
                          title: const Text('Display name'),
                          subtitle: Text(
                            data?['display_name'] as String? ?? '',
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.edit),
                            tooltip: 'Edit display name',
                            onPressed:
                                () => _editName(
                                  context,
                                  ref,
                                  data?['display_name'] as String? ?? '',
                                  auth.userId!,
                                ),
                          ),
                        ),
                        ListTile(
                          title: const Text('Email'),
                          subtitle: Text(
                            data?['email'] as String? ??
                                auth.session!.user.email ??
                                '',
                          ),
                        ),
                        if (data?['role'] == 'ADMIN')
                          ListTile(
                            title: const Text('Administrator review'),
                            trailing: const Icon(
                              Icons.admin_panel_settings_outlined,
                            ),
                            onTap: () => context.push('/admin'),
                          ),
                      ],
                    ),
              ),
              ref
                  .watch(contributionStatsProvider)
                  .when(
                    skipLoadingOnRefresh: false,
                    skipLoadingOnReload: false,
                    loading:
                        () => const Center(child: CircularProgressIndicator()),
                    error:
                        (_, __) => Column(
                          children: [
                            const Text(
                              'Contribution statistics could not be loaded.',
                            ),
                            TextButton(
                              onPressed:
                                  () =>
                                      ref.invalidate(contributionStatsProvider),
                              child: const Text('Retry statistics'),
                            ),
                          ],
                        ),
                    data:
                        (stats) => Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry
                                in {
                                  'reports': 'Availability reports',
                                  'stations': 'Contributed stations',
                                  'evidence': 'Uploaded photographs',
                                }.entries)
                              SizedBox(
                                width: 160,
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Text(
                                      '${stats?[entry.key] ?? 0}\n${entry.value}',
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                  ),
              for (final entry
                  in {
                    'reports': 'My availability reports',
                    'stations': 'My contributed stations',
                    'evidence': 'My photographic evidence',
                  }.entries)
                ListTile(
                  title: Text(entry.value),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/profile/${entry.key}'),
                ),
              const SizedBox(height: 24),
              ListTile(
                title: const Text('Pending uploads'),
                trailing: const Icon(Icons.upload_file),
                onTap: () => context.push('/profile/pending-uploads'),
              ),
              OutlinedButton.icon(
                onPressed:
                    auth.loading
                        ? null
                        : () =>
                            ref.read(authControllerProvider.notifier).logout(),
                icon: const Icon(Icons.logout),
                label: const Text('Log out'),
              ),
            ],
            if (auth.loading) const LinearProgressIndicator(),
            if (auth.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  auth.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DisplayNameDialog extends StatefulWidget {
  const _DisplayNameDialog({required this.name});
  final String name;
  @override
  State<_DisplayNameDialog> createState() => _DisplayNameDialogState();
}

class _DisplayNameDialogState extends State<_DisplayNameDialog> {
  late final _controller = TextEditingController(text: widget.name);
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Display name'),
    content: Form(
      key: _form,
      child: TextFormField(
        controller: _controller,
        maxLength: 255,
        autofocus: true,
        validator:
            (value) =>
                value == null || value.trim().isEmpty
                    ? 'Enter a display name.'
                    : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, _controller.text.trim());
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}
