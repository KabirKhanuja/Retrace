import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../model/reconstruction.dart';
import '../../theme/tokens.dart';
import 'kit.dart' hide Marker;

/// The day's stops on a real Google map: numbered stops joined by the route.
/// [interactive] false gives a still card; tapping it opens the full map.
class RouteMap extends StatefulWidget {
  const RouteMap({
    super.key,
    required this.stops,
    required this.selected,
    required this.onSelect,
    this.interactive = false,
    this.onTap,
  });
  final List<EventCluster> stops;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool interactive;
  final VoidCallback? onTap;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  GoogleMapController? map;

  LatLng _ll(EventCluster c) => LatLng(c.centroid!.lat, c.centroid!.lng);

  LatLngBounds get _bounds {
    final lats = widget.stops.map((c) => c.centroid!.lat),
        lngs = widget.stops.map((c) => c.centroid!.lng);
    const pad = 0.002;
    return LatLngBounds(
      southwest: LatLng(
        lats.reduce(math.min) - pad,
        lngs.reduce(math.min) - pad,
      ),
      northeast: LatLng(
        lats.reduce(math.max) + pad,
        lngs.reduce(math.max) + pad,
      ),
    );
  }

  Size _size = Size.zero;

  /// Frames every stop. Waits for the page transition so the view has its
  /// final size; padding is kept under a quarter of the view, as Maps requires.
  Future<void> _fit(GoogleMapController c, [int attempt = 0]) async {
    await Future.delayed(Duration(milliseconds: attempt == 0 ? 450 : 300));
    if (!mounted) return;
    final side = math.min(_size.width, _size.height);
    final pad = math.max(
      8.0,
      math.min(widget.interactive ? 80.0 : 36.0, side / 4 - 2),
    );
    try {
      await c.moveCamera(CameraUpdate.newLatLngBounds(_bounds, pad));
    } catch (_) {
      if (attempt < 4) _fit(c, attempt + 1);
    }
  }

  @override
  void didUpdateWidget(RouteMap old) {
    super.didUpdateWidget(old);
    if (old.interactive != widget.interactive && map != null) _fit(map!);
    if (old.selected != widget.selected && widget.interactive) {
      map
          ?.animateCamera(
            CameraUpdate.newLatLng(_ll(widget.stops[widget.selected])),
          )
          .catchError((_) {});
    }
  }

  @override
  void dispose() {
    map?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pts = [for (final c in widget.stops) _ll(c)];
    final b = _bounds;
    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        return GoogleMap(
          initialCameraPosition: CameraPosition(
            target: LatLng(
              (b.southwest.latitude + b.northeast.latitude) / 2,
              (b.southwest.longitude + b.northeast.longitude) / 2,
            ),
            zoom: 12,
          ),
          style: dark ? _darkStyle : _lightStyle,
          onMapCreated: (c) {
            map = c;
            _fit(c);
          },
          markers: {
            for (var i = 0; i < pts.length; i++)
              Marker(
                markerId: MarkerId('s$i'),
                position: pts[i],
                icon: BitmapDescriptor.defaultMarkerWithHue(
                  i == widget.selected ? 18 : 245,
                ),
                zIndexInt: i == widget.selected ? 2 : 1,
                infoWindow: InfoWindow(
                  title:
                      '${i + 1}. ${widget.stops[i].place ?? widget.stops[i].label}',
                  snippet: hm(widget.stops[i].start),
                ),
                onTap: () => widget.onSelect(i),
              ),
          },
          polylines: {
            Polyline(
              polylineId: const PolylineId('route'),
              points: pts,
              color: Brand.indigo,
              width: 4,
              patterns: [PatternItem.dash(18), PatternItem.gap(10)],
              jointType: JointType.round,
            ),
          },
          gestureRecognizers: widget.interactive
              ? {
                  Factory<OneSequenceGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                  ),
                }
              : const {},
          onTap: widget.onTap == null ? null : (_) => widget.onTap!(),
          myLocationButtonEnabled: false,
          zoomControlsEnabled: widget.interactive,
          mapToolbarEnabled: false,
          compassEnabled: false,
          rotateGesturesEnabled: widget.interactive,
          scrollGesturesEnabled: widget.interactive,
          zoomGesturesEnabled: widget.interactive,
          tiltGesturesEnabled: false,
          liteModeEnabled: false,
        );
      },
    );
  }
}

/// Full-screen map of the route with a strip of stops underneath.
// Quiet map styles: fewer POIs so the route reads first.
const _lightStyle = '''[
{"featureType":"poi","stylers":[{"visibility":"off"}]},
{"featureType":"transit","stylers":[{"visibility":"off"}]},
{"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#f2f1f7"}]},
{"featureType":"water","elementType":"geometry","stylers":[{"color":"#c9c6f0"}]},
{"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
{"featureType":"road.arterial","elementType":"geometry","stylers":[{"color":"#fde7c4"}]},
{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#ffd79a"}]},
{"elementType":"labels.text.fill","stylers":[{"color":"#5d5a7a"}]}
]''';

const _darkStyle = '''[
{"elementType":"geometry","stylers":[{"color":"#151236"}]},
{"elementType":"labels.text.fill","stylers":[{"color":"#9d99c7"}]},
{"elementType":"labels.text.stroke","stylers":[{"color":"#151236"}]},
{"featureType":"poi","stylers":[{"visibility":"off"}]},
{"featureType":"transit","stylers":[{"visibility":"off"}]},
{"featureType":"road","elementType":"geometry","stylers":[{"color":"#2a2560"}]},
{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#4a3b7a"}]},
{"featureType":"water","elementType":"geometry","stylers":[{"color":"#0b0a24"}]}
]''';
