import 'package:flutter/material.dart';
import 'package:octane/core/theme/app_theme.dart';

class OctaneBrand extends StatelessWidget {
  const OctaneBrand({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: Space.hero,
          height: Space.hero,
          decoration: BoxDecoration(
            color: c.primary,
            borderRadius: const BorderRadius.all(Design.radius),
          ),
          child: Icon(
            Icons.local_gas_station_rounded,
            color: c.onPrimary,
            size: Design.icon,
          ),
        ),
        const SizedBox(width: Space.sm),
        Flexible(
          child: Text(
            'Octane',
            style: Design.wordmark.copyWith(color: c.primary),
          ),
        ),
      ],
    );
  }
}

class Notice extends StatelessWidget {
  const Notice(
    this.message, {
    this.icon = Icons.info_outline_rounded,
    this.error = false,
    super.key,
  });
  final String message;
  final IconData icon;
  final bool error;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final color = error ? c.error : c.onSurfaceVariant;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              error ? Icons.error_outline_rounded : icon,
              size: 20,
              color: color,
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium!.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BusyLine extends StatelessWidget {
  const BusyLine(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.all(Space.md),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: Space.md),
          Flexible(child: Text(message)),
        ],
      ),
    ),
  );
}

class SheetGrip extends StatelessWidget {
  const SheetGrip({super.key});
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: Space.hero,
      height: Space.xs,
      margin: const EdgeInsets.only(bottom: Space.md),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.outlineVariant,
        borderRadius: const BorderRadius.all(Design.radius),
      ),
    ),
  );
}
