import 'package:web/web.dart' as web;

/// skwasm runs multi-threaded only on a cross-origin isolated page; the
/// JavaScript build (CanvasKit) draws on the page's own thread everywhere.
final bool drawsOnOwnThread =
    const bool.fromEnvironment('dart.tool.dart2wasm') &&
    web.window.crossOriginIsolated;
