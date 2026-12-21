import 'package:flutter/material.dart';

class StationFacility {
  const StationFacility({
    required this.code,
    required this.label,
    this.details,
  });

  factory StationFacility.fromJson(Map<String, dynamic> json) =>
      StationFacility(
        code: json['code'] as String,
        label: json['label'] as String,
        details: json['details'] as String?,
      );

  final String code;
  final String label;
  final String? details;

  IconData get icon => switch (code) {
    'wheelchair' || 'accessible_toilets' => Icons.accessible_forward,
    'air_filling' => Icons.tire_repair,
    'toilets' => Icons.wc,
    'drinking_water' => Icons.water_drop_outlined,
    'car_wash' => Icons.local_car_wash_outlined,
    'convenience_store' => Icons.storefront_outlined,
    'atm' => Icons.local_atm,
    _ => Icons.check_circle_outline,
  };
}

class StationFacilities extends StatelessWidget {
  const StationFacilities({required this.facilities, super.key});
  final List<StationFacility> facilities;

  @override
  Widget build(BuildContext context) {
    if (facilities.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Facilities', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final facility in facilities)
                Chip(
                  avatar: Icon(facility.icon, size: 20),
                  label: Text(
                    [
                      facility.label,
                      if (facility.details?.isNotEmpty == true)
                        facility.details!,
                    ].join(' · '),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Mapped in OpenStreetMap; facilities may have changed.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
