import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/station.dart';

String crowdLabel(String? level) => switch (level) {
  'LOW' => 'Low',
  'MODERATE' => 'Moderate',
  'BUSY' => 'Busy',
  _ => 'No recent crowd reports',
};

class CrowdSnapshot {
  CrowdSnapshot.fromJson(Map<String, dynamic> json)
    : level = json['level'] as String?,
      reportedAt =
          DateTime.tryParse(json['reported_at'] as String? ?? '')?.toUtc(),
      expiresAt =
          DateTime.tryParse(json['expires_at'] as String? ?? '')?.toUtc(),
      evaluatedAt = DateTime.parse(json['evaluated_at'] as String).toUtc(),
      reportCount = json['report_count'] as int? ?? 0;
  final String? level;
  final DateTime? reportedAt, expiresAt;
  final DateTime evaluatedAt;
  final int reportCount;
  final Stopwatch _elapsed = Stopwatch()..start();
  DateTime get serverNow => evaluatedAt.add(_elapsed.elapsed);
  bool freshAt(DateTime now) =>
      ['LOW', 'MODERATE', 'BUSY'].contains(level) &&
      reportedAt != null &&
      expiresAt != null &&
      !reportedAt!.isAfter(now) &&
      expiresAt!.isAfter(now) &&
      now.difference(reportedAt!) < const Duration(hours: 1);
}

final crowdProvider = FutureProvider.autoDispose.family<CrowdSnapshot, String>((
  ref,
  id,
) async {
  final response = await ref
      .watch(apiClientProvider)
      .get<Map<String, dynamic>>('/stations/$id/crowd');
  return CrowdSnapshot.fromJson(response.data!);
});

class CrowdLevelPanel extends ConsumerStatefulWidget {
  const CrowdLevelPanel({required this.station, super.key});
  final FuelStation station;
  @override
  ConsumerState<CrowdLevelPanel> createState() => _CrowdLevelPanelState();
}

class _CrowdLevelPanelState extends ConsumerState<CrowdLevelPanel>
    with WidgetsBindingObserver {
  Timer? _tick;
  int _seconds = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _start() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !TickerMode.of(context)) return;
      setState(() {}); // Expire the visible label at the one-hour boundary.
      if (++_seconds % 60 == 0)
        ref.invalidate(crowdProvider(widget.station.id));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(crowdProvider(widget.station.id));
      _start();
    } else {
      _tick?.cancel();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _report() async {
    if (ref.read(authControllerProvider).userId == null) {
      final login = await context.push<bool>('/login');
      if (!mounted ||
          login != true ||
          ref.read(authControllerProvider).userId == null)
        return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CrowdReportSheet(stationId: widget.station.id),
    );
    if (mounted) ref.invalidate(crowdProvider(widget.station.id));
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(crowdProvider(widget.station.id));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Crowd level', style: Theme.of(context).textTheme.titleLarge),
            status.when(
              loading: () => const Text('Checking recent reports…'),
              error:
                  (_, __) => TextButton(
                    onPressed:
                        () => ref.invalidate(crowdProvider(widget.station.id)),
                    child: const Text('Crowd reports unavailable · retry'),
                  ),
              data: (data) {
                final now = data.serverNow;
                if (!data.freshAt(now))
                  return const Text('No recent crowd reports');
                final minutes = now.difference(data.reportedAt!).inMinutes;
                return Text(
                  '${crowdLabel(data.level)} · ${minutes == 0 ? "just now" : "$minutes min ago"}\nLatest community report · ${data.reportCount} reporting ${data.reportCount == 1 ? "person" : "people"} in the last hour',
                );
              },
            ),
            const Text(
              'Reports expire after 1 hour. Crowds may change sooner.',
            ),
            TextButton.icon(
              onPressed: widget.station.cachedAt == null ? _report : null,
              icon: const Icon(Icons.groups_outlined),
              label: const Text('Report crowd level'),
            ),
          ],
        ),
      ),
    );
  }
}

class CrowdReportSheet extends ConsumerStatefulWidget {
  const CrowdReportSheet({required this.stationId, super.key});
  final String stationId;
  @override
  ConsumerState<CrowdReportSheet> createState() => _CrowdReportSheetState();
}

class _CrowdReportSheetState extends ConsumerState<CrowdReportSheet> {
  String _level = 'LOW';
  bool _busy = false;
  String? _error, _submissionId;
  late final String? _owner = ref.read(authControllerProvider).userId;
  late final int _generation =
      ref.read(authControllerProvider.notifier).generation;
  bool get _sameAccount =>
      mounted &&
      _owner != null &&
      ref.read(authControllerProvider).userId == _owner &&
      ref.read(authControllerProvider.notifier).generation == _generation;
  Future<void> _submit() async {
    if (_busy || !_sameAccount) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final gps = await ref
          .read(locationServiceProvider)
          .getCurrentLocation(timeLimit: const Duration(seconds: 15));
      if (!_sameAccount) return;
      if (!gps.accuracyMeters.isFinite ||
          gps.accuracyMeters <= 0 ||
          gps.accuracyMeters > 35) {
        setState(
          () =>
              _error =
                  'GPS accuracy must be 35 m or better. Move to an open area and retry.',
        );
        return;
      }
      _submissionId ??= const Uuid().v4();
      await ref
          .read(apiClientProvider)
          .post(
            '/stations/${widget.stationId}/crowd',
            userId: _owner!,
            data: {
              'level': _level,
              'submission_id': _submissionId,
              'latitude': gps.latitude,
              'longitude': gps.longitude,
              'gps_accuracy_meters': gps.accuracyMeters,
            },
          );
      if (!mounted || !_sameAccount) return;
      ref.invalidate(crowdProvider(widget.stationId));
      Navigator.of(context).pop();
    } on DioException catch (e) {
      if (!_sameAccount) return;
      final body = e.response?.data;
      setState(
        () =>
            _error =
                body is Map && body['detail'] is String
                    ? body['detail'] as String
                    : 'Could not confirm the report. Retry to check the same submission.',
      );
    } catch (_) {
      if (_sameAccount)
        setState(
          () =>
              _error =
                  'Check location permissions and your connection, then retry.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      20 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Report crowd level',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Choose what you see now. Your nearby GPS location is checked but is not saved with this report.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final level in ['LOW', 'MODERATE', 'BUSY'])
                ChoiceChip(
                  label: Text(crowdLabel(level)),
                  selected: _level == level,
                  onSelected:
                      _busy
                          ? null
                          : (_) => setState(() {
                            if (_level == level) return;
                            _level = level;
                            _submissionId = null;
                          }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Visible for 1 hour. You can update this station every 5 minutes.',
          ),
          if (_error != null) Text(_error!),
          if (_busy) const LinearProgressIndicator(),
          FilledButton(
            onPressed: _busy || !_sameAccount ? null : _submit,
            child: Text(
              _busy
                  ? 'Checking location and submitting…'
                  : 'Submit crowd report',
            ),
          ),
        ],
      ),
    ),
  );
}
