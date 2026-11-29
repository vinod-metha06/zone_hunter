import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import '../services/disk_tile_provider.dart';

enum MapStyle {
  satellite,     // Google Satellite Hybrid (Photo + Street Names, ultra-deep zoom 20+ worldwide)
  esriSatellite, // Esri World Imagery (Clean pure aerial, capped at native 17 with overscaling)
  darkVector,    // OpenStreetMap with dark tactical inversion filter (No API key)
  cartoDark,     // Carto Dark Matter (requires CARTO API key)
}

/// Configuration for Map Tile Providers in ZoneHunter.
///
/// Defaults to [MapStyle.satellite] (Google Satellite Hybrid) for ultra-deep
/// street-level zoom without hitting "Map data not yet available" cutoffs.
class MapConfig {
  // Compile-time environment variable: --dart-define=CARTO_API_KEY=your_key
  static const String _envCartoKey = String.fromEnvironment('CARTO_API_KEY');

  // Runtime override
  static String? _runtimeCartoKey;

  /// Active CARTO API Key
  static String get cartoApiKey {
    if (_runtimeCartoKey != null && _runtimeCartoKey!.isNotEmpty) {
      return _runtimeCartoKey!;
    }
    return _envCartoKey;
  }

  /// Set CARTO API key dynamically at runtime
  static void setCartoApiKey(String key) {
    _runtimeCartoKey = key.trim();
  }

  /// Whether a valid CARTO API key is set
  static bool get hasCartoApiKey => cartoApiKey.isNotEmpty;

  /// Currently selected map style (defaults to Ultra-Deep Satellite View)
  static final ValueNotifier<MapStyle> activeStyleNotifier =
      ValueNotifier<MapStyle>(MapStyle.satellite);

  static MapStyle get activeStyle => activeStyleNotifier.value;

  static set activeStyle(MapStyle style) {
    activeStyleNotifier.value = style;
  }

  /// Cycles to the next available map style
  static void cycleStyle() {
    switch (activeStyle) {
      case MapStyle.satellite:
        activeStyle = MapStyle.esriSatellite;
        break;
      case MapStyle.esriSatellite:
        activeStyle = MapStyle.darkVector;
        break;
      case MapStyle.darkVector:
        if (hasCartoApiKey) {
          activeStyle = MapStyle.cartoDark;
        } else {
          activeStyle = MapStyle.satellite;
        }
        break;
      case MapStyle.cartoDark:
        activeStyle = MapStyle.satellite;
        break;
    }
  }

  /// Human-readable display label
  static String get styleDisplayName {
    switch (activeStyle) {
      case MapStyle.satellite:
        return '🛰️ SATELLITE (ULTRA)';
      case MapStyle.esriSatellite:
        return '🌍 ESRI AERIAL';
      case MapStyle.darkVector:
        return '🛣️ DARK STREET VIEW';
      case MapStyle.cartoDark:
        return '🌌 CARTO DARK';
    }
  }

  /// Corresponding icon for the active style
  static IconData get styleIcon {
    switch (activeStyle) {
      case MapStyle.satellite:
        return Icons.satellite_alt;
      case MapStyle.esriSatellite:
        return Icons.public;
      case MapStyle.darkVector:
        return Icons.streetview;
      case MapStyle.cartoDark:
        return Icons.dark_mode;
    }
  }

  /// Builds the active TileLayer based on [activeStyle]
  static TileLayer buildTacticalTileLayer([MapStyle? style]) {
    final selected = style ?? activeStyle;

    switch (selected) {
      case MapStyle.satellite:
        // Google Satellite Hybrid: Ultra-high resolution down to level 20+
        // Works globally with zero missing-data tiles and includes street & landmark labels.
        return TileLayer(
          urlTemplate: 'https://{s}.google.com/vt/lyrs=y&x={x}&y={y}&z={z}',
          subdomains: const ['mt0', 'mt1', 'mt2', 'mt3'],
          maxNativeZoom: 20,
          maxZoom: 22,
          keepBuffer: 4,
          panBuffer: 1,
          tileProvider: DiskCachedTileProvider(cacheNamespace: 'gsat'),
          userAgentPackageName: 'com.zonehunter.zone_hunter',
        );

      case MapStyle.esriSatellite:
        // Esri High-Resolution World Imagery:
        // Capped at native zoom 17 so flutter_map scales/overscales cleanly without
        // ever hitting Esri's "Map data not yet available" tile limit!
        return TileLayer(
          urlTemplate:
              'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
          maxNativeZoom: 17,
          maxZoom: 22,
          keepBuffer: 4,
          panBuffer: 1,
          tileProvider: DiskCachedTileProvider(cacheNamespace: 'esri'),
          userAgentPackageName: 'com.zonehunter.zone_hunter',
        );

      case MapStyle.darkVector:
        // OpenStreetMap + Inversion Filter (100% Free, No API Key Required)
        return TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          maxNativeZoom: 19,
          maxZoom: 22,
          keepBuffer: 4,
          panBuffer: 1,
          tileProvider: DiskCachedTileProvider(cacheNamespace: 'osm'),
          userAgentPackageName: 'com.zonehunter.zone_hunter',
          tileBuilder: darkModeTileBuilder,
        );

      case MapStyle.cartoDark:
        // Native CARTO Dark Matter (requires free key from carto.com/basemaps/apikey)
        return TileLayer(
          urlTemplate: hasCartoApiKey
              ? 'https://{s}.basemaps.cartocdn.com/rastertiles/dark_all/{z}/{x}/{y}{r}.png?key={apiKey}'
              : 'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png',
          additionalOptions: {
            if (hasCartoApiKey) 'apiKey': cartoApiKey,
          },
          subdomains: const ['a', 'b', 'c', 'd'],
          maxNativeZoom: 19,
          maxZoom: 22,
          userAgentPackageName: 'com.zonehunter.zone_hunter',
        );
    }
  }
}
