import 'package:flutter/material.dart';

class StationFacility {
  const StationFacility({
    required this.code,
    required this.label,
    this.details,
    this.availability = 'UNKNOWN',
  });

  factory StationFacility.fromJson(Map<String, dynamic> json) =>
      StationFacility(
        code: json['code'] as String,
        label: json['label'] as String,
        details: json['details'] as String?,
        // Older API responses contained sourced entries only. Older cached
        // checklists can instead carry the previous qualification in details.
        availability:
            json['availability'] as String? ??
            (json['details'] == 'Not confirmed'
                ? 'UNKNOWN'
                : 'MAPPED_AVAILABLE'),
      );

  final String code;
  final String label;
  final String? details;
  final String availability;

  bool get hasMappedInformation => availability == 'MAPPED_AVAILABLE';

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

const _facilityCategories = [
  StationFacility(code: 'wheelchair', label: 'Wheelchair access'),
  StationFacility(code: 'air_filling', label: 'Air filling'),
  StationFacility(code: 'toilets', label: 'Toilets'),
  StationFacility(
    code: 'accessible_toilets',
    label: 'Wheelchair-accessible toilets',
  ),
  StationFacility(code: 'drinking_water', label: 'Drinking water'),
  StationFacility(code: 'car_wash', label: 'Car wash'),
  StationFacility(code: 'convenience_store', label: 'Convenience shop'),
  StationFacility(code: 'atm', label: 'ATM'),
];

class StationFacilities extends StatelessWidget {
  const StationFacilities({required this.facilities, super.key});
  final List<StationFacility> facilities;

  @override
  Widget build(BuildContext context) {
    final mapped = {
      for (final facility in facilities)
        if (facility.hasMappedInformation) facility.code: facility,
    };
    final checklist = [
      for (final category in _facilityCategories)
        mapped[category.code] ?? category,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Facilities to check',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final facility in checklist)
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
            'Ask the station about availability and access.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
