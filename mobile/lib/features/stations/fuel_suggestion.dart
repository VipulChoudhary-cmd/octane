import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/add_station_screen.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station.dart';

final ownFuelSuggestionsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, id) async {
      final account = ref.watch(authControllerProvider.select((s) => s.userId));
      ref.watch(discoveryRevisionProvider);
      if (account == null) return [];
      final response = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>(
            '/stations/$id/fuel-suggestions/me',
            userId: account,
            queryParameters: {'limit': 100},
          );
      return (response.data!['items'] as List).cast<Map<String, dynamic>>();
    });

class FuelSuggestionPanel extends ConsumerStatefulWidget {
  const FuelSuggestionPanel({required this.station, super.key});
  final FuelStation station;
  @override
  ConsumerState<FuelSuggestionPanel> createState() =>
      _FuelSuggestionPanelState();
}

class _FuelSuggestionPanelState extends ConsumerState<FuelSuggestionPanel> {
  bool busy = false;
  String? message;
  @override
  Widget build(BuildContext context) {
    final account = ref.watch(authControllerProvider.select((s) => s.userId));
    final suggestions = ref.watch(
      ownFuelSuggestionsProvider(widget.station.id),
    );
    ref.listen(authControllerProvider.select((s) => s.userId), (_, __) {
      if (mounted) {
        setState(() {
          busy = false;
          message = null;
        });
      }
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          icon: const Icon(Icons.add_circle_outline),
          label: Text(
            busy ? 'Submitting suggestion…' : 'Suggest a missing fuel offering',
          ),
          onPressed:
              busy
                  ? null
                  : () async {
                    if (account == null) {
                      context.push('/login');
                      return;
                    }
                    final epoch =
                        ref.read(authControllerProvider.notifier).generation;
                    final fuel = await showDialog<String>(
                      context: context,
                      builder:
                          (_) => _FuelChoice(
                            station: widget.station,
                            pending:
                                (suggestions.valueOrNull ?? [])
                                    .where((i) => i['state'] == 'PENDING')
                                    .map((i) => i['fuel_type_id'])
                                    .toSet(),
                          ),
                    );
                    if (fuel == null ||
                        !mounted ||
                        ref.read(authControllerProvider).userId != account ||
                        ref.read(authControllerProvider.notifier).generation !=
                            epoch) {
                      return;
                    }
                    setState(() {
                      busy = true;
                      message = null;
                    });
                    try {
                      await ref
                          .read(apiClientProvider)
                          .post(
                            '/stations/${widget.station.id}/fuel-suggestions',
                            userId: account,
                            data: {'fuel_type_id': fuel},
                          );
                      if (!mounted ||
                          ref.read(authControllerProvider).userId != account ||
                          ref
                                  .read(authControllerProvider.notifier)
                                  .generation !=
                              epoch) {
                        return;
                      }
                      ref.invalidate(
                        ownFuelSuggestionsProvider(widget.station.id),
                      );
                      setState(
                        () =>
                            message =
                                'Suggestion submitted for administrator review. It is not yet an established offering.',
                      );
                    } catch (error) {
                      if (mounted &&
                          ref.read(authControllerProvider).userId == account &&
                          ref
                                  .read(authControllerProvider.notifier)
                                  .generation ==
                              epoch) {
                        setState(
                          () =>
                              message =
                                  error is DioException &&
                                          error.response?.statusCode == 409
                                      ? 'This fuel is already offered or awaiting review. Refresh to check.'
                                      : 'Suggestion could not be confirmed. Reconnect or sign in again, then retry.',
                        );
                      }
                    } finally {
                      if (mounted &&
                          ref.read(authControllerProvider).userId == account &&
                          ref
                                  .read(authControllerProvider.notifier)
                                  .generation ==
                              epoch) {
                        setState(() => busy = false);
                      }
                    }
                  },
        ),
        if (message != null) Text(message!),
        if (account != null) ...[
          for (final pending
              in suggestions.valueOrNull ?? <Map<String, dynamic>>[])
            Text(
              'Fuel suggestion: ${pending['state']}${pending['reason'] == null ? '' : ' · ${pending['reason']}'}',
            ),
          if (suggestions.hasError)
            TextButton(
              onPressed:
                  () => ref.invalidate(
                    ownFuelSuggestionsProvider(widget.station.id),
                  ),
              child: const Text('Retry suggestion status'),
            ),
        ],
      ],
    );
  }
}

class _FuelChoice extends ConsumerWidget {
  const _FuelChoice({required this.station, required this.pending});
  final FuelStation station;
  final Set<Object?> pending;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AlertDialog(
    title: const Text('Suggest missing offering'),
    content: SizedBox(
      width: 360,
      child: ref
          .watch(fuelCatalogProvider)
          .when(
            loading: () => const LinearProgressIndicator(),
            error:
                (_, __) => TextButton(
                  onPressed: () => ref.invalidate(fuelCatalogProvider),
                  child: const Text('Retry fuel catalog'),
                ),
            data: (catalog) {
              final fuels =
                  catalog.fuels
                      .where(
                        (f) =>
                            !station.fuels.any((s) => s.id == f.id) &&
                            !pending.contains(f.id),
                      )
                      .toList();
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Suggest only products you know are offered here. An administrator will review the information.',
                    ),
                    if (fuels.isEmpty)
                      const Text(
                        'All catalog fuels are offered or already awaiting review.',
                      ),
                    for (final fuel in fuels)
                      ListTile(
                        title: Text(fuel.name),
                        onTap: () => Navigator.pop(context, fuel.id),
                      ),
                  ],
                ),
              );
            },
          ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}
