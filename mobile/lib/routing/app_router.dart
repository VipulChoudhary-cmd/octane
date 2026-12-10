import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/auth/auth_screen.dart';
import 'package:octane/features/map/map_screen.dart';
import 'package:octane/features/profile/profile_screen.dart';
import 'package:octane/features/stations/add_station_screen.dart';
import 'package:octane/features/stations/nearby_screen.dart';
import 'package:octane/features/stations/station_details_screen.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/osm_attribution.dart';
import 'package:octane/features/profile/contribution_history_screen.dart';
import 'package:octane/features/profile/pending_uploads_screen.dart';
import 'package:octane/features/admin/admin_screen.dart';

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
      GoRoute(
        path: '/admin',
        builder: (_, __) => const AdminScreen(),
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
          GoRoute(
            path: '/stations/:stationId',
            builder:
                (_, state) => StationDetailsScreen(
                  stationId: state.pathParameters['stationId']!,
                  preview:
                      state.extra is FuelStation
                          ? state.extra as FuelStation
                          : null,
                ),
            routes: [
              GoRoute(
                path: 'gallery',
                builder:
                    (_, state) => StationGalleryScreen(
                      stationId: state.pathParameters['stationId']!,
                    ),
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
          BottomNavigationBar(
            currentIndex: _calculateSelectedIndex(context),
            onTap: (index) => _onItemTapped(index, context),
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.map_outlined),
                activeIcon: Icon(Icons.map),
                label: 'Map',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.near_me_outlined),
                activeIcon: Icon(Icons.near_me),
                label: 'Nearby',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.add_circle_outline),
                activeIcon: Icon(Icons.add_circle),
                label: 'Add',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.person_outline),
                activeIcon: Icon(Icons.person),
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
    if (location.startsWith('/add')) return 2;
    if (location.startsWith('/profile')) return 3;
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
        GoRouter.of(context).go('/add');
        break;
      case 3:
        GoRouter.of(context).go('/profile');
        break;
    }
  }
}

/// Simple Phase 1 placeholder screen.
class PlaceholderScreen extends StatelessWidget {
  final String title;
  final IconData icon;

  const PlaceholderScreen({super.key, required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 64, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text(
              "Octane Phase 1 Foundation",
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
