import 'dart:async';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/navigation_progress.dart';
import 'package:octane/features/directions/navigation_voice.dart';

enum NavigationPhase { idle, starting, navigating, paused, arrived }

class NavigationState {
  const NavigationState({
    this.phase = NavigationPhase.idle,
    this.route,
    this.position,
    this.nextStep = 1,
    this.turnMeters = 0,
    this.remainingMeters = 0,
    this.remainingSeconds = 0,
    this.progressFraction = 0,
    this.muted = false,
    this.voiceAvailable = false,
    this.rerouting = false,
    this.guidanceHeld = false,
    this.message,
  });
  final NavigationPhase phase;
  final DrivingRoute? route;
  final LatLng? position;
  final int nextStep;
  final double turnMeters, remainingMeters, remainingSeconds;
  final double progressFraction;
  final bool muted, voiceAvailable, rerouting, guidanceHeld;
  final String? message;
  bool get running => phase == NavigationPhase.navigating;
  NavigationState copy({
    NavigationPhase? phase,
    DrivingRoute? route,
    LatLng? position,
    int? nextStep,
    double? turnMeters,
    double? remainingMeters,
    double? remainingSeconds,
    double? progressFraction,
    bool? muted,
    bool? voiceAvailable,
    bool? rerouting,
    bool? guidanceHeld,
    String? message,
    bool clearMessage = false,
  }) => NavigationState(
    phase: phase ?? this.phase,
    route: route ?? this.route,
    position: position ?? this.position,
    nextStep: nextStep ?? this.nextStep,
    turnMeters: turnMeters ?? this.turnMeters,
    remainingMeters: remainingMeters ?? this.remainingMeters,
    remainingSeconds: remainingSeconds ?? this.remainingSeconds,
    progressFraction: progressFraction ?? this.progressFraction,
    muted: muted ?? this.muted,
    voiceAvailable: voiceAvailable ?? this.voiceAvailable,
    rerouting: rerouting ?? this.rerouting,
    guidanceHeld: guidanceHeld ?? this.guidanceHeld,
    message: clearMessage ? null : message ?? this.message,
  );
}

final navigationVoiceProvider = Provider<NavigationVoice>(
  (ref) => NavigationVoice(),
);
final navigationProvider = StateNotifierProvider.autoDispose
    .family<NavigationController, NavigationState, String>(
      (ref, id) => NavigationController(
        id,
        ref.watch(directionsRepositoryProvider),
        ref.watch(locationServiceProvider),
        ref.watch(navigationVoiceProvider),
      ),
    );

class NavigationController extends StateNotifier<NavigationState> {
  NavigationController(
    this.stationId,
    this.repository,
    this.location,
    this.voice, {
    DateTime Function()? now,
  }) : now = now ?? DateTime.now,
       super(const NavigationState());
  final String stationId;
  final DirectionsRepository repository;
  final LocationService location;
  final NavigationVoice voice;
  final DateTime Function() now;
  StreamSubscription<GpsReading>? _gps;
  Timer? _watchdog;
  CancelToken? _request;
  int _epoch = 0, _offCount = 0, _arrivalCount = 0;
  bool _disposed = false;
  DateTime? _lastRequest, _retryAt, _offSince, _lastReceived;
  GpsReading? _lastFix;
  DateTime? _routeOriginTime;
  NavigationProgress? _progress;
  double _along = 0;
  final Set<String> _said = {};

  bool _current(int epoch) => !_disposed && epoch == _epoch;
  bool _usable(GpsReading fix) =>
      fix.latitude.isFinite &&
      fix.longitude.isFinite &&
      fix.latitude.abs() <= 90 &&
      fix.longitude.abs() <= 180 &&
      fix.accuracyMeters.isFinite &&
      fix.accuracyMeters > 0 &&
      fix.accuracyMeters <= 35 &&
      now().difference(fix.timestamp).abs() <= const Duration(seconds: 10);
  LatLng _point(GpsReading fix) => LatLng(fix.latitude, fix.longitude);

  Future<void> start() async {
    if (_disposed || state.phase == NavigationPhase.starting || state.running) {
      return;
    }
    final epoch = ++_epoch;
    _request?.cancel();
    final cancel = _request = CancelToken();
    state = NavigationState(
      phase: NavigationPhase.starting,
      muted: state.muted,
      route: state.route,
      message: 'Getting a fresh location and route…',
    );
    try {
      final fix = await location.getCurrentLocation(
        timeLimit: const Duration(seconds: 20),
      );
      if (!_current(epoch)) return;
      if (!_usable(fix)) {
        throw const FormatException('Precise, fresh GPS is required.');
      }
      if (_retryAt != null && now().isBefore(_retryAt!)) {
        throw const FormatException(
          'Routing is busy. Wait before resuming navigation.',
        );
      }
      _lastRequest = now();
      final route = await repository.fetch(stationId, fix, cancel);
      if (!_current(epoch)) return;
      _install(route, fix);
      final available = await voice.initialize();
      if (!_current(epoch)) return;
      // A slow speech engine must not make an old GPS fix look current.
      state = state.copy(
        phase: NavigationPhase.navigating,
        voiceAvailable: available,
        clearMessage: true,
      );
      await voice.keepAwake(true);
      if (!_current(epoch)) return;
      _lastFix = null;
      _lastReceived = now();
      _sample(fix);
      _gps = location.watchNavigation().listen(
        _sample,
        onError: (Object error) {
          if (_current(epoch)) {
            pause('Location unavailable. Check precise location and resume.');
          }
        },
        onDone: () {
          if (_current(epoch) && state.running) {
            pause('Location updates stopped. Resume navigation.');
          }
        },
      );
      _watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
        if (_current(epoch) &&
            state.running &&
            _lastReceived != null &&
            now().difference(_lastReceived!) > const Duration(seconds: 15)) {
          _hold('Waiting for an accurate GPS signal. Guidance is paused.');
        }
      });
    } catch (error) {
      if (!_current(epoch)) return;
      _backoff(error);
      state = state.copy(
        phase: NavigationPhase.paused,
        rerouting: false,
        guidanceHeld: true,
        message: _failure(error),
      );
      await voice.keepAwake(false);
    }
  }

  void _install(DrivingRoute route, GpsReading fix) {
    if (route.stationId != stationId ||
        route.steps.length < 2 ||
        navigationDistance(_point(fix), route.points.first) > 75) {
      throw const FormatException(
        'No usable driving start was found nearby. Move to a mapped road and retry.',
      );
    }
    _progress = NavigationProgress(route);
    _routeOriginTime = fix.timestamp;
    _along = 0;
    _offCount = 0;
    _offSince = null;
    _arrivalCount = 0;
    _said.clear();
    state = state.copy(
      route: route,
      position: _point(fix),
      nextStep: 1,
      remainingMeters: route.distanceMeters,
      remainingSeconds: route.durationSeconds,
      progressFraction: 0,
      rerouting: false,
      guidanceHeld: false,
      clearMessage: true,
    );
  }

  void _hold(String message) {
    if (!state.running) return;
    _offCount = 0;
    _offSince = null;
    _arrivalCount = 0;
    state = state.copy(guidanceHeld: true, message: message);
    unawaited(voice.stop());
  }

  void _sample(GpsReading fix) {
    if (_disposed || !state.running) return;
    if (!_usable(fix)) {
      _hold('Waiting for an accurate GPS signal. Guidance is paused.');
      return;
    }
    final previous = _lastFix;
    if (previous != null && !fix.timestamp.isAfter(previous.timestamp)) return;
    final seconds =
        previous == null
            ? math.max(
              2.0,
              fix.timestamp
                      .difference(_routeOriginTime ?? fix.timestamp)
                      .inMilliseconds /
                  1000,
            )
            : fix.timestamp.difference(previous.timestamp).inMilliseconds /
                1000;
    if (previous != null &&
        navigationDistance(_point(previous), _point(fix)) >
            seconds * 60 + previous.accuracyMeters + fix.accuracyMeters + 20) {
      _hold('GPS position jumped. Waiting for a reliable signal.');
      return;
    }
    _lastFix = fix;
    _lastReceived = now();
    state = state.copy(position: _point(fix));
    if (state.rerouting) return;
    final tracker = _progress!;
    final projection = tracker.project(
      _point(fix),
      _along,
      math.max(120, math.min(2000, seconds * 55 + 50)),
    );
    final threshold = math.max(40, fix.accuracyMeters * 2);
    if (projection.distance > threshold) {
      _arrivalCount = 0;
      _offCount++;
      _offSince ??= now();
      state = state.copy(
        guidanceHeld: true,
        message:
            'Off route. Recalculating when a reliable location and routing slot are available…',
      );
      unawaited(voice.stop());
      if (_offCount >= 3 &&
          now().difference(_offSince!) >= const Duration(seconds: 6) &&
          (_lastRequest == null ||
              now().difference(_lastRequest!) >= const Duration(seconds: 30)) &&
          (_retryAt == null || !now().isBefore(_retryAt!))) {
        unawaited(_reroute(fix));
      }
      return;
    }
    _offCount = 0;
    _offSince = null;
    _along = math.max(_along, projection.along);
    final next = tracker.nextStep(_along);
    final turn = math.max(
      0.0,
      tracker.cumulative[tracker.route.steps[next].pointIndex] - _along,
    );
    state = state.copy(
      nextStep: next,
      turnMeters: turn,
      remainingMeters: tracker.remainingMeters(_along),
      remainingSeconds: tracker.remainingSeconds(_along),
      progressFraction:
          tracker.length <= 0 ? 1 : (_along / tracker.length).clamp(0, 1),
      guidanceHeld: false,
      clearMessage: true,
    );
    if (tracker.length - _along <= 30 &&
        navigationDistance(_point(fix), tracker.route.points.last) <= 35) {
      _arrivalCount++;
      if (_arrivalCount >= 2) {
        unawaited(_arrive());
        return;
      }
    } else {
      _arrivalCount = 0;
    }
    _announce();
  }

  Future<void> _reroute(GpsReading fix) async {
    final epoch = _epoch;
    final cancel = _request = CancelToken();
    _lastRequest = now();
    state = state.copy(
      rerouting: true,
      guidanceHeld: true,
      message: 'Recalculating your route…',
    );
    try {
      final route = await repository.fetch(stationId, fix, cancel);
      if (!_current(epoch) || !state.running) return;
      _install(route, fix);
      // Re-evaluate from the latest fix, not the now-old request origin.
      final latest = _lastFix;
      // Keep the request fix as the progress reference so a slow route response
      // still permits the distance actually travelled during the request.
      _lastFix =
          latest != null && latest.timestamp.isAfter(fix.timestamp)
              ? fix
              : null;
      if (latest != null) _sample(latest);
    } catch (error) {
      if (!_current(epoch) || !state.running || cancel.isCancelled) return;
      _backoff(error);
      state = state.copy(
        rerouting: false,
        guidanceHeld: true,
        message:
            '${_failure(error)} Keeping the previous route; turn guidance is paused while off route.',
      );
      if (error is DioException && error.response?.statusCode == 404) {
        pause('This station is no longer available. Close navigation.');
      }
    }
  }

  void _backoff(Object error) {
    var seconds = 30;
    if (error is DioException) {
      final raw = error.response?.headers.value('retry-after');
      seconds = math.max(seconds, int.tryParse(raw ?? '') ?? 0);
    }
    _retryAt = now().add(Duration(seconds: seconds.clamp(30, 86400)));
  }

  String _failure(Object error) {
    if (error is FormatException) return error.message;
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map &&
          data['detail'] is String &&
          (data['detail'] as String).length <= 240) {
        return data['detail'] as String;
      }
    }
    return 'Navigation could not be loaded. Check GPS and your connection, then resume.';
  }

  void _announce({bool repeat = false}) {
    if (!state.running ||
        state.guidanceHeld ||
        state.muted ||
        !state.voiceAvailable) {
      return;
    }
    final step = state.route!.steps[state.nextStep];
    final distance = state.turnMeters;
    final stage =
        distance <= 35
            ? 0
            : distance <= 120
            ? 1
            : distance <= 350
            ? 2
            : 3;
    final key = '${state.nextStep}:$stage';
    if (!repeat && !_said.add(key)) return;
    final instruction =
        step.type == 'arrive'
            ? 'Approach the end of the route and check the station entrance'
            : step.instruction;
    final text =
        distance <= 35
            ? instruction
            : 'In ${routeDistance(distance)}, $instruction';
    final epoch = _epoch;
    unawaited(
      voice.speak(text).then((ok) {
        if (_current(epoch) && state.running && !ok) {
          state = state.copy(voiceAvailable: false);
        }
      }),
    );
  }

  void repeatInstruction() => _announce(repeat: true);
  void toggleMute() {
    if (_disposed) return;
    state = state.copy(muted: !state.muted);
    if (state.muted) {
      unawaited(voice.stop());
    } else {
      _announce(repeat: true);
    }
  }

  Future<void> _arrive() async {
    final epoch = _epoch;
    final shouldSpeak = !state.muted && state.voiceAvailable;
    state = state.copy(
      phase: NavigationPhase.arrived,
      remainingMeters: 0,
      remainingSeconds: 0,
      progressFraction: 1,
      message: 'Route complete. Check the station entrance.',
    );
    _watchdog?.cancel();
    await _gps?.cancel();
    _gps = null;
    if (!_current(epoch)) return;
    if (shouldSpeak) {
      await voice.speak('Route complete. Check the station entrance.');
    }
    if (!_current(epoch)) return;
    await voice.keepAwake(false);
  }

  void pause([
    String message =
        'Navigation paused while Octane is not active. Tap Resume navigation when ready.',
  ]) {
    if (_disposed ||
        (state.phase != NavigationPhase.starting && !state.running)) {
      return;
    }
    _epoch++;
    _request?.cancel();
    unawaited(_gps?.cancel());
    _gps = null;
    _watchdog?.cancel();
    unawaited(voice.stop());
    unawaited(voice.keepAwake(false));
    state = state.copy(
      phase: NavigationPhase.paused,
      rerouting: false,
      guidanceHeld: true,
      message: message,
    );
  }

  void stop() {
    if (_disposed) return;
    pause('Navigation stopped.');
    _epoch++;
    _request?.cancel();
    _watchdog?.cancel();
    unawaited(_gps?.cancel());
    _gps = null;
    unawaited(voice.keepAwake(false));
    state = NavigationState(muted: state.muted);
    unawaited(voice.shutdown());
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _request?.cancel();
    _watchdog?.cancel();
    unawaited(_gps?.cancel());
    unawaited(voice.keepAwake(false));
    unawaited(voice.shutdown());
    super.dispose();
  }
}
