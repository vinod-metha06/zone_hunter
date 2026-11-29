import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:path_provider/path_provider.dart';

/// Lightweight disk-backed TileProvider for flutter_map.
///
/// Caches downloaded map tiles in the app's temporary directory so previously
/// viewed arena areas load instantaneously even with weak or zero internet.
class DiskCachedTileProvider extends TileProvider {
  final String cacheNamespace;
  static Directory? _cacheDir;
  static final HttpClient _httpClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6);

  DiskCachedTileProvider({required this.cacheNamespace});

  Future<Directory?> _getCacheDir() async {
    if (kIsWeb) return null;
    if (_cacheDir != null) return _cacheDir;
    try {
      final temp = await getTemporaryDirectory();
      final dir = Directory('${temp.path}/zone_hunter_tiles');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    if (kIsWeb) {
      return NetworkImage(url, headers: headers);
    }
    final key = '${cacheNamespace}_${coordinates.z}_${coordinates.x}_${coordinates.y}';
    return _DiskCachedTileImageProvider(
      url: url,
      cacheKey: key,
      headers: headers,
      getCacheDir: _getCacheDir,
      httpClient: _httpClient,
    );
  }
}

class _DiskCachedTileImageProvider
    extends ImageProvider<_DiskCachedTileImageProvider> {
  final String url;
  final String cacheKey;
  final Map<String, String> headers;
  final Future<Directory?> Function() getCacheDir;
  final HttpClient httpClient;

  const _DiskCachedTileImageProvider({
    required this.url,
    required this.cacheKey,
    required this.headers,
    required this.getCacheDir,
    required this.httpClient,
  });

  @override
  Future<_DiskCachedTileImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<_DiskCachedTileImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _DiskCachedTileImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      informationCollector: () => [
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<String>('URL', url),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    _DiskCachedTileImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final dir = await getCacheDir();
    File? cacheFile;
    if (dir != null) {
      cacheFile = File('${dir.path}/$cacheKey.tile');
      if (await cacheFile.exists()) {
        final cachedBytes = await cacheFile.readAsBytes();
        if (cachedBytes.isNotEmpty) {
          final buffer = await ui.ImmutableBuffer.fromUint8List(cachedBytes);
          return decode(buffer);
        }
      }
    }

    final request = await httpClient.getUrl(Uri.parse(url));
    headers.forEach((k, v) => request.headers.add(k, v));
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw NetworkImageLoadException(
        statusCode: response.statusCode,
        uri: Uri.parse(url),
      );
    }

    final bytes = await consolidateHttpClientResponseBytes(response);
    if (bytes.isEmpty) {
      throw Exception('Empty tile response for $url');
    }

    if (cacheFile != null) {
      cacheFile.writeAsBytes(bytes, flush: false).catchError((_) => cacheFile!);
    }

    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _DiskCachedTileImageProvider &&
        other.cacheKey == cacheKey &&
        other.url == url;
  }

  @override
  int get hashCode => Object.hash(cacheKey, url);
}
