import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/vehicles/garage_controller.dart';
import 'package:octane/features/vehicles/vehicle.dart';
import 'package:octane/features/vehicles/trip_planner_screen.dart';

void vehicleMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

class GarageScreen extends ConsumerWidget {
  const GarageScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogue = ref.watch(vehicleCatalogueProvider);
    final garage = ref.watch(garageProvider);
    void edit([SavedVehicle? vehicle]) => Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => VehicleEditor(vehicle: vehicle)),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Vehicle'),
        actions: [
          IconButton(
            tooltip: 'Add vehicle',
            onPressed:
                garage.valueOrNull?.saving == false && catalogue.hasValue
                    ? () => edit()
                    : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: catalogue.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error:
            (_, __) => Center(
              child: TextButton(
                onPressed: () => ref.invalidate(vehicleCatalogueProvider),
                child: const Text('Retry vehicle catalogue'),
              ),
            ),
        data:
            (specs) => garage.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error:
                  (_, __) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Saved vehicles could not be read. Your stored data has not been replaced.',
                        ),
                        TextButton(
                          onPressed: () => ref.invalidate(garageProvider),
                          child: const Text('Retry saved vehicles'),
                        ),
                      ],
                    ),
                  ),
              data:
                  (data) => ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(
                        'Your vehicle. Your journey.',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${specs.map((s) => s.make).toSet().length} companies · '
                        '${specs.map((s) => '${s.make}/${s.model}').toSet().length} model families · ${specs.length} engine / battery variants',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Saved on this device, separately for each account or guest. No registration number is needed.',
                      ),
                      const SizedBox(height: 16),
                      if (data.saving) const LinearProgressIndicator(),
                      if (data.vehicles.isEmpty) ...[
                        const Icon(Icons.directions_car_outlined, size: 64),
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Choose your company, model and variant. We fill in the details.',
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: () => edit(),
                          icon: const Icon(Icons.add),
                          label: const Text('Add your vehicle'),
                        ),
                      ],
                      if (data.selected != null)
                        FilledButton.icon(
                          onPressed:
                              data.saving
                                  ? null
                                  : () => Navigator.of(context).push<void>(
                                    MaterialPageRoute(
                                      builder:
                                          (_) => const TripDestinationScreen(),
                                    ),
                                  ),
                          icon: const Icon(Icons.route),
                          label: const Text('Plan a fuel / charging trip'),
                        ),
                      const SizedBox(height: 12),
                      for (final v in data.vehicles)
                        _VehicleCard(
                          vehicle: v,
                          spec: findVehicleSpec(specs, v.specId),
                          selected: data.selected?.id == v.id,
                          saving: data.saving,
                          edit: () => edit(v),
                        ),
                      const SizedBox(height: 12),
                      const Text(
                        'The catalogue covers selected India powertrains, not every year or trim. Choose the matching engine / battery generation. Check the required fuel grade in your handbook. Range and mileage are adjustable starting estimates, not certified figures.',
                      ),
                    ],
                  ),
            ),
      ),
    );
  }
}

class _VehicleCard extends ConsumerWidget {
  const _VehicleCard({
    required this.vehicle,
    required this.spec,
    required this.selected,
    required this.saving,
    required this.edit,
  });
  final SavedVehicle vehicle;
  final VehicleSpec? spec;
  final bool selected, saving;
  final VoidCallback edit;
  Future<void> change(
    BuildContext context,
    Future<void> Function() operation,
  ) async {
    try {
      await operation();
    } catch (_) {
      if (context.mounted) {
        vehicleMessage(context, 'Could not save this change. Please retry.');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              spec?.electric == true
                  ? Icons.electric_car
                  : Icons.directions_car,
            ),
            title: Text(
              vehicle.nickname.isEmpty
                  ? spec?.title ?? 'Catalogue entry unavailable'
                  : vehicle.nickname,
            ),
            subtitle: Text(
              [
                if (vehicle.nickname.isNotEmpty && spec != null) spec!.title,
                spec?.variant ?? 'Edit to select another variant',
                '${vehicle.rangeKm.round()} km full-range estimate',
              ].join('\n'),
            ),
            trailing: selected ? const Chip(label: Text('Default')) : null,
          ),
          Wrap(
            spacing: 8,
            children: [
              if (!selected)
                TextButton(
                  onPressed:
                      saving
                          ? null
                          : () => change(
                            context,
                            () => ref
                                .read(garageProvider.notifier)
                                .select(vehicle.id),
                          ),
                  child: const Text('Use this vehicle'),
                ),
              TextButton.icon(
                onPressed: saving ? null : edit,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit'),
              ),
              TextButton.icon(
                onPressed:
                    saving
                        ? null
                        : () async {
                          final controller = ref.read(garageProvider.notifier);
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder:
                                (dialog) => AlertDialog(
                                  title: const Text('Remove vehicle?'),
                                  content: const Text(
                                    'This removes its saved details from this account on this device.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed:
                                          () => Navigator.pop(dialog, false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed:
                                          () => Navigator.pop(dialog, true),
                                      child: const Text('Remove'),
                                    ),
                                  ],
                                ),
                          );
                          if (confirmed == true &&
                              context.mounted &&
                              controller.mounted) {
                            await change(
                              context,
                              () => controller.remove(vehicle.id),
                            );
                          }
                        },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class VehicleEditor extends ConsumerStatefulWidget {
  const VehicleEditor({this.vehicle, super.key});
  final SavedVehicle? vehicle;
  @override
  ConsumerState<VehicleEditor> createState() => _VehicleEditorState();
}

class _VehicleEditorState extends ConsumerState<VehicleEditor> {
  final _form = GlobalKey<FormState>();
  final _nickname = TextEditingController(),
      _range = TextEditingController(),
      _efficiency = TextEditingController();
  late final String _owner;
  String? _category, _make, _model, _specId;
  bool _initialized = false, _saving = false;
  @override
  void initState() {
    super.initState();
    _owner = ref.read(authControllerProvider).userId ?? 'guest';
  }

  @override
  void dispose() {
    _nickname.dispose();
    _range.dispose();
    _efficiency.dispose();
    super.dispose();
  }

  void choose(VehicleSpec? spec) {
    _specId = spec?.id;
    _range.text = spec == null ? '' : spec.rangeKm.toStringAsFixed(0);
    _efficiency.text = spec == null ? '' : spec.efficiency.toStringAsFixed(1);
  }

  Future<void> _save(VehicleSpec spec) async {
    if (!_form.currentState!.validate() || _saving) return;
    final controller = ref.read(garageProvider.notifier);
    setState(() => _saving = true);
    try {
      await controller.save(
        SavedVehicle(
          id: widget.vehicle?.id ?? const Uuid().v4(),
          specId: spec.id,
          nickname: _nickname.text.trim(),
          rangeKm: double.parse(_range.text),
          efficiency: double.parse(_efficiency.text),
        ),
      );
      if (mounted &&
          _owner == (ref.read(authControllerProvider).userId ?? 'guest')) {
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        vehicleMessage(context, 'Vehicle could not be saved. Please retry.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_owner != (ref.watch(authControllerProvider).userId ?? 'guest')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Account changed')),
        body: const Center(
          child: Text('Close this form and open My Vehicle again.'),
        ),
      );
    }
    final catalogue = ref.watch(vehicleCatalogueProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.vehicle == null ? 'Add vehicle' : 'Edit vehicle'),
      ),
      body: catalogue.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error:
            (_, __) => Center(
              child: TextButton(
                onPressed: () => ref.invalidate(vehicleCatalogueProvider),
                child: const Text('Retry catalogue'),
              ),
            ),
        data: (specs) {
          if (!_initialized) {
            _initialized = true;
            final existing = widget.vehicle;
            final found =
                existing == null
                    ? null
                    : findVehicleSpec(specs, existing.specId);
            if (found != null) {
              _category = found.category;
              _make = found.make;
              _model = found.model;
              choose(found);
              _range.text = existing!.rangeKm.toString();
              _efficiency.text = existing.efficiency.toString();
            }
            _nickname.text = existing?.nickname ?? '';
          }
          final categories =
              specs.map((s) => s.category).toSet().toList()..sort();
          final makes =
              specs
                  .where((s) => s.category == _category)
                  .map((s) => s.make)
                  .toSet()
                  .toList()
                ..sort();
          final models =
              specs
                  .where((s) => s.category == _category && s.make == _make)
                  .map((s) => s.model)
                  .toSet()
                  .toList()
                ..sort();
          final variants =
              specs
                  .where(
                    (s) =>
                        s.category == _category &&
                        s.make == _make &&
                        s.model == _model,
                  )
                  .toList();
          final spec =
              _specId == null ? null : findVehicleSpec(specs, _specId!);
          return Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Select the engine / battery variant matching your vehicle. No need to type company or model details.',
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: ValueKey('category-$_category'),
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: 'Vehicle type'),
                  isExpanded: true,
                  items:
                      categories
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                  onChanged:
                      _saving
                          ? null
                          : (s) => setState(() {
                            _category = s;
                            _make = null;
                            _model = null;
                            choose(null);
                          }),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: ValueKey('make-$_make'),
                  initialValue: _make,
                  decoration: const InputDecoration(labelText: 'Company'),
                  isExpanded: true,
                  items:
                      makes
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                  onChanged:
                      _saving || makes.isEmpty
                          ? null
                          : (s) => setState(() {
                            _make = s;
                            _model = null;
                            choose(null);
                          }),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: ValueKey('model-$_model'),
                  initialValue: _model,
                  decoration: const InputDecoration(labelText: 'Model'),
                  isExpanded: true,
                  items:
                      models
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                  onChanged:
                      _saving || models.isEmpty
                          ? null
                          : (s) => setState(() {
                            _model = s;
                            choose(null);
                          }),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: ValueKey('variant-$_specId'),
                  initialValue: _specId,
                  decoration: const InputDecoration(
                    labelText: 'Engine / battery variant',
                  ),
                  isExpanded: true,
                  items:
                      variants
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(
                                s.variant,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                  onChanged:
                      _saving || variants.isEmpty
                          ? null
                          : (s) => setState(
                            () => choose(findVehicleSpec(specs, s!)),
                          ),
                ),
                if (spec != null) ...[
                  const SizedBox(height: 16),
                  Card.filled(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            spec.supportedFuels.map(energyLabel).join(' + '),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            'Trip calculations use ${energyLabel(spec.energy)}. Other fuel reserves are not added automatically.',
                          ),
                          if (spec.electric)
                            Text(
                              spec.connectors.isEmpty
                                  ? 'Proprietary charging: compatible public stops cannot be assumed.'
                                  : 'Mapped connector matching: ${spec.connectors.contains('type2_combo') ? 'CCS2 / ' : ''}Type 2',
                            ),
                          Text(spec.edition),
                          TextButton(
                            onPressed: () async {
                              try {
                                if (await launchUrl(
                                  Uri.parse(spec.source),
                                  mode: LaunchMode.externalApplication,
                                )) {
                                  return;
                                }
                              } catch (_) {}
                              if (context.mounted) {
                                vehicleMessage(
                                  context,
                                  'Could not open the vehicle source.',
                                );
                              }
                            },
                            child: const Text('View manufacturer source'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  TextFormField(
                    controller: _nickname,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Nickname (optional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Planning estimates',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Text(
                    'Prefilled starting assumptions, not manufacturer mileage or guaranteed range. Adjust to your actual experience for a better trip plan.',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _range,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Estimated full tank / full charge range',
                      suffixText: 'km',
                    ),
                    validator: (v) {
                      final n = double.tryParse(v ?? '');
                      return n != null && n.isFinite && n >= 10 && n <= 2000
                          ? null
                          : 'Enter a range from 10 to 2,000 km';
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _efficiency,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Estimated mileage / efficiency',
                      suffixText: 'km/${energyUnit(spec.energy)}',
                    ),
                    validator: (v) {
                      final n = double.tryParse(v ?? '');
                      return n != null && n.isFinite && n > 0 && n <= 100
                          ? null
                          : 'Enter an efficiency above 0 and up to 100';
                    },
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _saving ? null : () => _save(spec),
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Saving…' : 'Save vehicle'),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
