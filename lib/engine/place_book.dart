import '../model/signal.dart';

class NamedPlace {
  const NamedPlace(this.name, this.center, {this.radiusM = 350, this.aliases = const []});

  final String name;
  final GeoPoint center;
  final double radiusM;

  /// Extra words that refer to this place in free text, e.g. "seminar hall".
  final List<String> aliases;

  Map<String, dynamic> toJson() =>
      {'name': name, 'center': center.toJson(), 'radiusM': radiusM, 'aliases': aliases};

  factory NamedPlace.fromJson(Map<String, dynamic> j) => NamedPlace(
        j['name'] as String,
        GeoPoint.fromJson(j['center'] as Map<String, dynamic>),
        radiusM: (j['radiusM'] as num).toDouble(),
        aliases: (j['aliases'] as List).cast<String>(),
      );
}

/// Small on-device gazetteer. Places come from location-history visits and
/// from the sample day; nothing is looked up online.
class PlaceBook {
  PlaceBook([List<NamedPlace>? places]) : places = places ?? [];

  final List<NamedPlace> places;

  void add(NamedPlace p) {
    final i = places.indexWhere((x) => x.name.toLowerCase() == p.name.toLowerCase());
    if (i >= 0) {
      places[i] = p;
    } else {
      places.add(p);
    }
  }

  /// Nearest named place whose radius contains [g].
  NamedPlace? at(GeoPoint? g) {
    if (g == null) return null;
    NamedPlace? best;
    var bestD = double.infinity;
    for (final p in places) {
      final d = p.center.distanceTo(g);
      if (d <= p.radiusM && d < bestD) {
        best = p;
        bestD = d;
      }
    }
    return best;
  }

  /// Named place mentioned in free text (calendar locations, visit labels).
  NamedPlace? mentionedIn(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    final t = text.toLowerCase();
    NamedPlace? best;
    var bestLen = 0;
    for (final p in places) {
      for (final term in [p.name, ...p.aliases]) {
        final k = term.toLowerCase();
        if (k.length > bestLen && t.contains(k)) {
          best = p;
          bestLen = k.length;
        }
      }
    }
    return best;
  }

  /// Human label for a point: a place name, or "near" the closest one.
  String describe(GeoPoint g) {
    final hit = at(g);
    if (hit != null) return hit.name;
    NamedPlace? near;
    var d = double.infinity;
    for (final p in places) {
      final x = p.center.distanceTo(g);
      if (x < d) {
        d = x;
        near = p;
      }
    }
    if (near != null && d < 3000) return '${_km(d)} from ${near.name}';
    return g.toString();
  }

  static String _km(double m) =>
      m < 1000 ? '${(m / 50).round() * 50} m' : '${(m / 1000).toStringAsFixed(1)} km';
}
