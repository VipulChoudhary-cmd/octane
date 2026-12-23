import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:octane/features/places/place.dart';
import 'package:octane/features/places/place_search_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/directions/trip_destination.dart';

typedef LocationActionHandler =
    Future<void> Function(
      BuildContext context,
      WidgetRef ref,
      PlaceChoice choice,
    );
final locationActionHandlerProvider = Provider<LocationActionHandler>(
  (ref) => applyPlaceChoice,
);

Future<void> applyPlaceChoice(
  BuildContext context,
  WidgetRef ref,
  PlaceChoice choice,
) async {
  switch (choice.action) {
    case PlaceAction.map:
      ref.read(selectedMapStationProvider.notifier).state = null;
      ref.read(selectedMapPlaceProvider.notifier).state = choice.place;
      context.go('/map');
    case PlaceAction.nearby:
      final controller = ref.read(nearbyControllerProvider.notifier);
      unawaited(
        controller.searchAround(
          choice.place.latitude,
          choice.place.longitude,
          choice.place.name,
        ),
      );
      context.go('/nearby');
    case PlaceAction.trip:
      await openTripDestination(
        context,
        ref,
        choice.place.point,
        choice.place.name,
      );
  }
}

Future<PlaceChoice?> showLocationSearch(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<PlaceChoice>(
      MaterialPageRoute(builder: (_) => const PlaceSearchScreen()),
    );

class LocationSearchBar extends ConsumerWidget {
  const LocationSearchBar({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () async {
          final handler = ref.read(locationActionHandlerProvider);
          final choice = await showLocationSearch(context);
          if (choice != null && context.mounted)
            await handler(context, ref, choice);
        },
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.search),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Search city, locality, address or landmark',
                  maxLines: 2,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<PlaceAction?> showPlaceActions(
  BuildContext context,
  PlaceSuggestion place,
) => showModalBottomSheet<PlaceAction>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder:
      (sheet) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(place.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(place.address),
              Text('${place.kind} · ${place.source}'),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => Navigator.pop(sheet, PlaceAction.map),
                icon: const Icon(Icons.map_outlined),
                label: const Text('View on map'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(sheet, PlaceAction.nearby),
                icon: const Icon(Icons.local_gas_station_outlined),
                label: const Text('Find nearby stations'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(sheet, PlaceAction.trip),
                icon: const Icon(Icons.route),
                label: const Text('Plan a trip here'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Nearby results use this place as the search centre. Trip directions start from your current GPS location.',
              ),
            ],
          ),
        ),
      ),
);

class PlaceSearchScreen extends ConsumerStatefulWidget {
  const PlaceSearchScreen({super.key});
  @override
  ConsumerState<PlaceSearchScreen> createState() => _PlaceSearchScreenState();
}

class _PlaceSearchScreenState extends ConsumerState<PlaceSearchScreen> {
  final _text = TextEditingController();
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(placeSearchProvider),
        controller = ref.read(placeSearchProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Search locations')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              key: const Key('location-query'),
              controller: _text,
              autofocus: true,
              maxLength: 160,
              textInputAction: TextInputAction.search,
              onChanged: controller.setQuery,
              onSubmitted: (_) => controller.searchOnline(),
              decoration: InputDecoration(
                hintText: 'City, locality, address or landmark',
                labelText: 'Search Maharashtra',
                counterText: '',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: 'Clear location search',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _text.clear();
                    controller.setQuery('');
                  },
                ),
              ),
            ),
          ),
          if (state.loading)
            const LinearProgressIndicator(semanticsLabel: 'Finding places'),
          if (state.message != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(state.message!),
            ),
          if (state.query.length >= 3)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: state.loading ? null : controller.searchOnline,
                  icon: const Icon(Icons.travel_explore),
                  label: const Text('Search addresses & more places online'),
                ),
              ),
            ),
          Expanded(
            child:
                state.items.isEmpty
                    ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          state.query.length < 2
                              ? 'Find places across Maharashtra. Select a suggestion to choose what to do next.'
                              : state.loading
                              ? 'Looking for suggestions…'
                              : state.online
                              ? 'Try a more specific place, street or nearby city.'
                              : 'No offline match. Online suggestions start after you enter at least 3 characters.',
                        ),
                      ),
                    )
                    : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: state.items.length,
                      itemBuilder: (context, i) {
                        final place = state.items[i];
                        return ListTile(
                          leading: Icon(
                            place.kind == 'Railway station'
                                ? Icons.train_outlined
                                : place.kind == 'Address'
                                ? Icons.home_outlined
                                : Icons.location_on_outlined,
                          ),
                          title: Text(place.name),
                          subtitle: Text(
                            '${place.kind} · ${place.address}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            final navigator = Navigator.of(context);
                            FocusScope.of(context).unfocus();
                            final action = await showPlaceActions(
                              context,
                              place,
                            );
                            if (action != null && mounted) {
                              navigator.pop(PlaceChoice(place, action));
                            }
                          },
                        );
                      },
                    ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'GeoNames · © OpenStreetMap contributors / Photon',
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    onPressed:
                        () => showDialog<void>(
                          context: context,
                          builder:
                              (dialog) => AlertDialog(
                                title: const Text('Search sources & privacy'),
                                content: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Offline Maharashtra place names: GeoNames, CC BY 4.0; filtered and shortened. Online address / landmark suggestions: Photon using OpenStreetMap, ODbL. Data may be incomplete or outdated.\n\nOnline search sends only the entered search text to Octane and its search provider. It sends no account details or device GPS. Search history is not saved on your device. The free shared search service may be busy or unavailable.',
                                      ),
                                      for (final entry
                                          in {
                                            'GeoNames source & licence':
                                                'https://www.geonames.org/about.html',
                                            'CC BY 4.0':
                                                'https://creativecommons.org/licenses/by/4.0/',
                                            'OpenStreetMap attribution & licence':
                                                'https://www.openstreetmap.org/copyright',
                                            'Photon source & service policy':
                                                'https://github.com/komoot/photon',
                                          }.entries)
                                        TextButton(
                                          onPressed: () async {
                                            try {
                                              await launchUrl(
                                                Uri.parse(entry.value),
                                                mode:
                                                    LaunchMode
                                                        .externalApplication,
                                              );
                                            } catch (_) {}
                                          },
                                          child: Text(entry.key),
                                        ),
                                    ],
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(dialog),
                                    child: const Text('Close'),
                                  ),
                                ],
                              ),
                        ),
                    child: const Text('Sources, licences & search privacy'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
