import 'package:octane/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/config/env_config.dart';

typedef StationLocationMapBuilder =
    Widget Function(LatLng selected, ValueChanged<LatLng> onSelected);

// Only the native map is replaceable in widget tests; form and workflow stay real.
final stationLocationMapBuilderProvider = Provider<StationLocationMapBuilder>(
  (ref) =>
      (selected, onSelected) =>
          StationLocationPicker(selected: selected, onSelected: onSelected),
);

class StationLocationPicker extends StatefulWidget {
  const StationLocationPicker({
    required this.selected,
    this.showLocation = true,
    required this.onSelected,
    this.initialZoom = 17,
    this.height = 260,
    super.key,
  });
  final bool showLocation;
  final double initialZoom, height;
  final LatLng selected;
  final ValueChanged<LatLng> onSelected;
  @override
  State<StationLocationPicker> createState() => _StationLocationPickerState();
}

class _StationLocationPickerState extends State<StationLocationPicker> {
  MapLibreMapController? _controller;
  bool _ready = false;
  bool _drawing = false, _redraw = false, _markerError = false;
  Circle? _marker;
  @override
  void didUpdateWidget(covariant StationLocationPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _draw();
  }

  Future<void> _draw() async {
    _redraw = true;
    if (_drawing) return;
    _drawing = true;
    try {
      // Serialize native annotation writes so rapid taps cannot add extra markers.
      while (_redraw && mounted && _ready && _controller != null) {
        _redraw = false;
        final controller = _controller!;
        final options = CircleOptions(
          geometry: widget.selected,
          circleRadius: 10,
          circleColor: AppColors.hex(AppColors.primary),
          circleStrokeColor: AppColors.hex(AppColors.paper),
          circleStrokeWidth: 3,
        );
        if (_marker == null) {
          _marker = await controller.addCircle(options);
        } else {
          await controller.updateCircle(_marker!, options);
        }
        if (mounted) {
          await controller.animateCamera(
            CameraUpdate.newLatLng(widget.selected),
          );
        }
      }
    } catch (_) {
      if (mounted) setState(() => _markerError = true);
    } finally {
      _drawing = false;
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: Stack(
      children: [
        Positioned.fill(
          child: MapLibreMap(
            gestureRecognizers: {
              Factory<OneSequenceGestureRecognizer>(
                () => EagerGestureRecognizer(),
              ),
            },
            styleString: EnvConfig.mapStyleUrl,
            initialCameraPosition: CameraPosition(
              target: widget.selected,
              zoom: widget.initialZoom,
            ),
            onMapCreated: (controller) => _controller = controller,
            onStyleLoadedCallback: () {
              _ready = true;
              _marker = null;
              _draw();
            },
            onMapClick: (_, coordinates) => widget.onSelected(coordinates),
            myLocationEnabled: widget.showLocation,
            compassEnabled: true,
            attributionButtonPosition: AttributionButtonPosition.bottomRight,
          ),
        ),
        if (_markerError)
          Align(
            alignment: Alignment.bottomCenter,
            child: Card(
              child: TextButton(
                onPressed: () {
                  setState(() => _markerError = false);
                  _draw();
                },
                child: const Text('Could not position marker. Tap to retry.'),
              ),
            ),
          ),
      ],
    ),
  );
}
