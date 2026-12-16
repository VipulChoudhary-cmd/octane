import 'package:flutter/material.dart';

/// Database attribution remains visible on Map, Nearby and station details.
/// Map and database credits share a single persistent footer.
class OsmAttribution extends StatelessWidget {
  const OsmAttribution({super.key});

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      textStyle: Theme.of(context).textTheme.bodySmall,
      foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    onPressed:
        () => showDialog<void>(
          context: context,
          builder:
              (context) => AlertDialog(
                title: const Text('OpenStreetMap data'),
                content: const SingleChildScrollView(
                  child: SelectableText(
                    'Some station information comes from © OpenStreetMap contributors, '
                    'available under the Open Database License (ODbL 1.0). '
                    'Mapped stations await physical review. OpenStreetMap does not provide live fuel stock.\n\n'
                    'Source and license:\nhttps://www.openstreetmap.org/copyright\n\n'
                    'https://opendatacommons.org/licenses/odbl/1-0/\n\n'
                    'MapLibre · OpenFreeMap · OpenMapTiles\nhttps://openfreemap.org/\nhttps://openmaptiles.org/',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
        ),
    child: const Text(
      'Station data © OpenStreetMap contributors · ODbL',
      textAlign: TextAlign.center,
    ),
  );
}
