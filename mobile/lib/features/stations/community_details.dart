import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/admin/operations.dart';
import 'package:octane/features/admin/admin_screen.dart' show moderationReason;
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/add_station_screen.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/evidence_gallery.dart';
import 'package:octane/features/stations/evidence_image_picker.dart';
import 'package:octane/features/stations/evidence_image_validator.dart';

final communityOptionsProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>(
      (ref) async =>
          (await ref
              .watch(apiClientProvider)
              .get<Map<String, dynamic>>('community-detail-options')).data!,
    );
final communityDetailsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, (String, int)>((ref, key) async {
      ref.watch(discoveryRevisionProvider);
      final admin = ref.watch(adminProvider),
          account = ref.watch(authControllerProvider.select((s) => s.userId));
      return (await ref
          .watch(apiClientProvider)
          .get<Map<String, dynamic>>(
            '${admin ? 'admin/' : ''}stations/${key.$1}/community-details',
            userId: admin ? account : null,
            queryParameters: {'limit': 10, 'offset': key.$2},
          )).data!;
    });

class CommunityDetailsPanel extends ConsumerStatefulWidget {
  const CommunityDetailsPanel({required this.station, super.key});
  final FuelStation station;
  @override
  ConsumerState<CommunityDetailsPanel> createState() =>
      _CommunityDetailsPanelState();
}

class _CommunityDetailsPanelState extends ConsumerState<CommunityDetailsPanel> {
  int offset = 0;
  @override
  void didUpdateWidget(covariant CommunityDetailsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.station.id != widget.station.id) offset = 0;
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.station.id,
        data = ref.watch(communityDetailsProvider((id, offset)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Community reported',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'Photo-backed observations from nearby users. These do not establish verified offerings, live stock or charger compatibility.',
        ),
        FilledButton.icon(
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('Add fuel / charging details + photo'),
          onPressed:
              widget.station.cachedAt != null
                  ? null
                  : () async {
                    if (ref.read(authControllerProvider).userId == null) {
                      await context.push('/login');
                      if (!context.mounted ||
                          ref.read(authControllerProvider).userId == null)
                        return;
                    }
                    final saved = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder:
                            (_) => CommunityDetailForm(station: widget.station),
                      ),
                    );
                    if (saved == true && mounted) setState(() => offset = 0);
                  },
        ),
        if (widget.station.cachedAt != null)
          const Text('Connect and refresh this station to contribute.'),
        data.when(
          loading: () => const LinearProgressIndicator(),
          error:
              (_, __) => TextButton(
                onPressed:
                    () =>
                        ref.invalidate(communityDetailsProvider((id, offset))),
                child: const Text('Retry community details'),
              ),
          data: (page) {
            final items = (page['items'] as List).cast<Map<String, dynamic>>();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (items.isEmpty)
                  const Text('No community photos or details yet.'),
                for (final entry in items)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Community reported'),
                          Text(
                            entry['fuel_name'] as String? ??
                                entry['connector_label'] as String? ??
                                'Charging detail',
                          ),
                          if (entry['output_kw'] != null)
                            Text('${entry['output_kw']} kW reported'),
                          if (entry['connector_count'] != null)
                            Text(
                              '${entry['connector_count']} connectors reported',
                            ),
                          Text(
                            'Reported ${(entry['reported_at'] as String).replaceFirst('T', ' ').split('.').first} UTC',
                          ),
                          if (entry['moderation_state'] == 'VISIBLE')
                            InkWell(
                              onTap:
                                  () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder:
                                          (_) => Scaffold(
                                            appBar: AppBar(
                                              title: const Text(
                                                'Community photograph',
                                              ),
                                            ),
                                            body: InteractiveViewer(
                                              child: Center(
                                                child: EvidenceImage(
                                                  path:
                                                      entry['image_url']
                                                          as String,
                                                  fullScreen: true,
                                                ),
                                              ),
                                            ),
                                          ),
                                    ),
                                  ),
                              child: SizedBox(
                                height: 160,
                                width: double.infinity,
                                child: EvidenceImage(
                                  path: entry['image_url'] as String,
                                ),
                              ),
                            ),
                          if (ref.watch(adminProvider))
                            TextButton(
                              onPressed: () async {
                                final action =
                                    entry['moderation_state'] == 'VISIBLE'
                                        ? 'hide'
                                        : 'restore';
                                final reason = await moderationReason(
                                  context,
                                  '$action community contribution',
                                );
                                final account =
                                    ref.read(authControllerProvider).userId;
                                if (reason == null || account == null) return;
                                try {
                                  await ref
                                      .read(apiClientProvider)
                                      .post(
                                        'admin/evidence/${entry['image_id']}/$action',
                                        userId: account,
                                        data: {'reason': reason},
                                      );
                                  ref
                                      .read(discoveryRevisionProvider.notifier)
                                      .state++;
                                } catch (_) {
                                  if (context.mounted)
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Could not update visibility. Retry.',
                                        ),
                                      ),
                                    );
                                }
                              },
                              child: Text(
                                entry['moderation_state'] == 'VISIBLE'
                                    ? 'Hide community contribution'
                                    : 'Restore community contribution',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                Row(
                  children: [
                    if (offset > 0)
                      TextButton(
                        onPressed: () => setState(() => offset -= 10),
                        child: const Text('Previous'),
                      ),
                    if (page['has_more'] == true)
                      TextButton(
                        onPressed: () => setState(() => offset += 10),
                        child: const Text('More community reports'),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class CommunityDetailForm extends ConsumerStatefulWidget {
  const CommunityDetailForm({required this.station, super.key});
  final FuelStation station;
  @override
  ConsumerState<CommunityDetailForm> createState() =>
      _CommunityDetailFormState();
}

class _CommunityDetailFormState extends ConsumerState<CommunityDetailForm> {
  String kind = 'fuel';
  String? selected;
  XFile? photo;
  String? error;
  bool busy = false;
  final power = TextEditingController(), count = TextEditingController();
  String? owner;
  int? epoch;
  Map<String, dynamic>? attempt;
  @override
  void initState() {
    super.initState();
    owner = ref.read(authControllerProvider).userId;
    epoch = ref.read(authControllerProvider.notifier).generation;
  }

  bool get same =>
      mounted &&
      owner != null &&
      ref.read(authControllerProvider).userId == owner &&
      ref.read(authControllerProvider.notifier).generation == epoch;
  void edit() {
    attempt = null;
    error = null;
  }

  @override
  void dispose() {
    power.dispose();
    count.dispose();
    super.dispose();
  }

  Future<void> pick(bool camera) async {
    try {
      final picker = ref.read(evidenceImagePickerProvider);
      final file = await (camera ? picker.takePhoto() : picker.choosePhoto());
      if (file == null || !same) return;
      final issue = await ref
          .read(evidenceImageValidatorProvider)
          .validate(file);
      if (same)
        setState(() {
          if (issue != null) {
            error = issue;
          } else {
            photo = file;
            edit();
          }
        });
    } catch (_) {
      if (same)
        setState(
          () =>
              error =
                  'Could not access the photo. Check camera/photo permissions and try again.',
        );
    }
  }

  Future<void> submit() async {
    if (!same || busy) return;
    if (selected == null || photo == null) {
      setState(() => error = 'Select a fuel or connector and attach a photo.');
      return;
    }
    final kw =
        power.text.trim().isEmpty ? null : double.tryParse(power.text.trim());
    final n =
        count.text.trim().isEmpty ? null : int.tryParse(count.text.trim());
    if (kind == 'charging' &&
        ((power.text.trim().isNotEmpty &&
                (kw == null || !kw.isFinite || kw <= 0 || kw > 2000)) ||
            (count.text.trim().isNotEmpty &&
                (n == null || n < 1 || n > 100)))) {
      setState(
        () =>
            error =
                'Power must be above 0 and up to 2000 kW; connector count must be 1–100. Both are optional.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (attempt == null) {
        final gps = await ref
            .read(locationServiceProvider)
            .getCurrentLocation(timeLimit: const Duration(seconds: 15));
        if (!same) return;
        final age = DateTime.now().difference(gps.timestamp);
        if (age.isNegative ||
            age > const Duration(seconds: 30) ||
            !gps.accuracyMeters.isFinite ||
            gps.accuracyMeters <= 0 ||
            gps.accuracyMeters > 35)
          throw StateError(
            'Obtain a fresh GPS fix with accuracy of 35 m or better.',
          );
        attempt = {
          'submission_id': const Uuid().v4(),
          'latitude': gps.latitude,
          'longitude': gps.longitude,
          'gps_accuracy_meters': gps.accuracyMeters,
          if (kind == 'fuel') 'fuel_type_id': selected,
          if (kind == 'charging') ...{
            'connector_code': selected,
            if (kw != null) 'output_kw': kw,
            if (n != null) 'connector_count': n,
          },
        };
      }
      final body = FormData.fromMap({
        'payload': jsonEncode(attempt),
        'image_file': await MultipartFile.fromFile(
          photo!.path,
          filename: photo!.name,
        ),
      });
      if (!same) return;
      await ref
          .read(apiClientProvider)
          .post(
            'stations/${widget.station.id}/community-details',
            userId: owner!,
            data: body,
            options: Options(contentType: Headers.multipartFormDataContentType),
          );
      if (!same) return;
      ref.read(discoveryRevisionProvider.notifier).state++;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Published immediately as Community reported.'),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (same)
        setState(
          () =>
              error =
                  e is DioException
                      ? switch (e.response?.statusCode) {
                        422 =>
                          'Check your selection, photo and GPS. You must be at or near this station.',
                        429 =>
                          'Daily contribution limit reached. Try again later.',
                        507 =>
                          'Photo storage is full. Nothing was published; retry later.',
                        409 =>
                          'This submission conflicts or was moderated. Edit the details to start a new submission.',
                        401 || 403 => 'Sign in again to contribute.',
                        _ =>
                          'Could not confirm publication. Keep this form open and retry; the same submission will not be duplicated.',
                      }
                      : e is StateError
                      ? e.message
                      : 'Could not get your location or upload the photo. Check your connection, location permission and retry.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authControllerProvider);
    final signedIn = same,
        options = ref.watch(communityOptionsProvider),
        catalog = ref.watch(fuelCatalogProvider);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Add community details')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              widget.station.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'Publish what you can see here. Sign-in, nearby GPS and one photo are required. Appears immediately as Community reported; no administrator approval.',
            ),
            const Text(
              'Photos are public. Avoid faces, number plates and personal documents. GPS checks proximity; it does not verify the claim.',
            ),
            if (!signedIn)
              const Text('Account changed. Close this form and sign in again.'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'fuel', label: Text('Fuel')),
                ButtonSegment(value: 'charging', label: Text('Charging')),
              ],
              selected: {kind},
              onSelectionChanged:
                  busy
                      ? null
                      : (v) => setState(() {
                        kind = v.single;
                        selected = null;
                        power.clear();
                        count.clear();
                        edit();
                      }),
            ),
            if (kind == 'fuel')
              catalog.when(
                loading: () => const LinearProgressIndicator(),
                error:
                    (_, __) => TextButton(
                      onPressed: () => ref.invalidate(fuelCatalogProvider),
                      child: const Text('Retry fuel list'),
                    ),
                data:
                    (data) => DropdownButtonFormField<String>(
                      key: const Key('community-fuel'),
                      initialValue: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Fuel observed',
                      ),
                      items: [
                        for (final f in data.fuels.where(
                          (f) => f.category != 'ELECTRIC',
                        ))
                          DropdownMenuItem(value: f.id, child: Text(f.name)),
                      ],
                      onChanged:
                          busy
                              ? null
                              : (v) => setState(() {
                                selected = v;
                                edit();
                              }),
                    ),
              ),
            if (kind == 'charging')
              options.when(
                loading: () => const LinearProgressIndicator(),
                error:
                    (_, __) => TextButton(
                      onPressed: () => ref.invalidate(communityOptionsProvider),
                      child: const Text('Retry connector list'),
                    ),
                data:
                    (data) => DropdownButtonFormField<String>(
                      key: const Key('community-connector'),
                      initialValue: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Connector observed',
                      ),
                      items: [
                        for (final c in data['connectors'] as List)
                          DropdownMenuItem(
                            value: c['code'] as String,
                            child: Text(c['label'] as String),
                          ),
                      ],
                      onChanged:
                          busy
                              ? null
                              : (v) => setState(() {
                                selected = v;
                                edit();
                              }),
                    ),
              ),
            if (kind == 'charging') ...[
              TextField(
                controller: power,
                enabled: !busy,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Power on charger label (kW, optional)',
                ),
                onChanged: (_) => setState(edit),
              ),
              TextField(
                controller: count,
                enabled: !busy,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Connector count (optional)',
                ),
                onChanged: (_) => setState(edit),
              ),
            ],
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : () => pick(true),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Take photo'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => pick(false),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Choose photo'),
                ),
              ],
            ),
            if (photo != null) const Text('Photo attached'),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            FilledButton.icon(
              onPressed: busy || !signedIn ? null : submit,
              icon: const Icon(Icons.publish),
              label: Text(
                busy ? 'Publishing…' : 'Publish as Community reported',
              ),
            ),
            const Text(
              'You may add up to 10 photo contributions per day. Moderators can hide or restore contributions. Reported stock may change; check the photo and timestamp.',
            ),
          ],
        ),
      ),
    );
  }
}
