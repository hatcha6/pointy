import 'package:flutter/foundation.dart';

/// The width to decode a picture with see-through pixels at: [pixels], or
/// on the web its own width.
///
/// On the web a picture decoded smaller is drawn into a page canvas and
/// handed on as if its colours were already multiplied by their
/// see-through-ness. In Safari they are not, so every faint pixel came out
/// solid: the eSIM banner's globe, a white at 7 %, showed as a white disc
/// on the owner's iPhone (Dec 2026). Decoded at its own size the picture
/// takes the browser's own path, which is right. Opaque pictures (card art)
/// are unharmed and still decode small.
int? translucentDecodeWidth(int pixels) => kIsWeb ? null : pixels;
