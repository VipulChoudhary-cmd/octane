import 'package:octane/features/admin/operations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/auth/auth_screen.dart';
import 'package:octane/features/map/map_screen.dart';
import 'package:octane/features/profile/profile_screen.dart';
import 'package:octane/features/stations/add_station_screen.dart';
import 'package:octane/features/stations/nearby_screen.dart';
import 'package:octane/features/stations/discovery_tools.dart';
import 'package:octane/features/stations/station_details_screen.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/osm_attribution.dart';
import 'package:octane/features/profile/contribution_history_screen.dart';
import 'package:octane/features/profile/pending_uploads_screen.dart';
import 'package:octane/features/admin/admin_screen.dart';
import 'package:octane/features/vehicles/garage_screen.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);
final GlobalKey<NavigatorState> _shellNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'shell',
);

/// Master GoRouter navigation configuration with ShellRoute bottom bar.
class _RouterRefresh extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh();
  ref.listen(
    authControllerProvider.select((state) => state.userId),
    (_, __) => refresh.refresh(),
  );
  final router = GoRouter(
    refreshListenable: refresh,
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/map',
    routes: [
      GoRoute(path: '/vehicles', builder: (_, __) => const GarageScreen()),
      GoRoute(path: '/dashboard', builder: (_, __) => const Dashboard()),
      GoRoute(
        path: '/admin',
        builder:
            (_, state) => AdminScreen(
              section: state.uri.queryParameters['section'] ?? 'stations',
            ),
        routes: [
          GoRoute(
            path: 'stations/:id',
            builder:
                (_, state) =>
                    AdminStationScreen(id: state.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/login',
        builder:
            (context, state) => AuthScreen(
              returnTo: state.uri.queryParameters['from'] ?? '/profile',
            ),
      ),
      GoRoute(
        path: '/register',
        builder:
            (context, state) => AuthScreen(
              register: true,
              returnTo: state.uri.queryParameters['from'] ?? '/profile',
            ),
      ),
      // A station can be pushed above a root-level admin page. Re-entering
      // the shell there would mount a second navigator with the same key.
      GoRoute(
        path: '/stations/:stationId',
        builder:
            (_, state) => ScaffoldWithBottomNavBar(
              child: StationDetailsScreen(
                stationId: state.pathParameters['stationId']!,
                preview:
                    state.extra is FuelStation
                        ? state.extra as FuelStation
                        : null,
              ),
            ),
        routes: [
          GoRoute(
            path: 'gallery',
            builder:
                (_, state) => ScaffoldWithBottomNavBar(
                  child: StationGalleryScreen(
                    stationId: state.pathParameters['stationId']!,
                  ),
                ),
          ),
        ],
      ),
      ShellRoute(
        navigatorKey: _shellNavigatorKey,
        builder: (context, state, child) {
          return ScaffoldWithBottomNavBar(child: child);
        },
        routes: [
          GoRoute(path: '/map', builder: (context, state) => const MapScreen()),
          GoRoute(
            path: '/nearby',
            builder: (context, state) => const NearbyScreen(),
          ),
          GoRoute(
            path: '/add',
            builder: (context, state) => const AddStationScreen(),
          ),
          GoRoute(
            path: '/favourites',
            builder: (_, __) => const FavouritesScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
            routes: [
              GoRoute(
                path: 'pending-uploads',
                builder: (_, __) => const PendingUploadsScreen(),
              ),
              for (final kind in ['reports', 'stations', 'evidence'])
                GoRoute(
                  path: kind,
                  builder: (_, __) => ContributionHistoryScreen(kind: kind),
                ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// Scaffolding that wraps the active route with the 4-tab bottom navigation bar.
class ScaffoldWithBottomNavBar extends StatelessWidget {
  final Widget child;

  const ScaffoldWithBottomNavBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: child,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const OsmAttribution(),
          NavigationBar(
            selectedIndex: _calculateSelectedIndex(context),
            onDestinationSelected: (index) => _onItemTapped(index, context),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.map_outlined),
                selectedIcon: Icon(Icons.map_rounded),
                label: 'Map',
              ),
              NavigationDestination(
                icon: Icon(Icons.near_me_outlined),
                selectedIcon: Icon(Icons.near_me_rounded),
                label: 'Nearby',
              ),
              NavigationDestination(
                icon: Icon(Icons.favorite_border_rounded),
                selectedIcon: Icon(Icons.favorite_rounded),
                label: 'Favourites',
              ),
              NavigationDestination(
                icon: Icon(Icons.add_circle_outline),
                selectedIcon: Icon(Icons.add_circle_rounded),
                label: 'Add',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Profile',
              ),
            ],
          ),
        ],
      ),
    );
  }

  static int _calculateSelectedIndex(BuildContext context) {
    final String location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/map')) return 0;
    if (location.startsWith('/nearby')) return 1;
    if (location.startsWith('/favourites')) return 2;
    if (location.startsWith('/add')) return 3;
    if (location.startsWith('/profile')) return 4;
    return 0;
  }

  void _onItemTapped(int index, BuildContext context) {
    switch (index) {
      case 0:
        GoRouter.of(context).go('/map');
        break;
      case 1:
        GoRouter.of(context).go('/nearby');
        break;
      case 2:
        GoRouter.of(context).go('/favourites');
        break;
      case 3:
        GoRouter.of(context).go('/add');
        break;
      case 4:
        GoRouter.of(context).go('/profile');
        break;
    }
  }
}
