import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

Uint8List? _decodeImagePayload(String payload) {
  try {
    final Uint8List decoded = base64Decode(payload.trim());
    return decoded.isEmpty ? null : decoded;
  } on FormatException {
    return null;
  }
}

/// Renders a base64-encoded image without letting a bad payload take the
/// screen down.
///
/// Every card used to call `base64Decode(...)` straight inside `build`. That
/// throws a `FormatException` on anything that is not valid base64, and a throw
/// inside `build` is not recoverable — the whole wallet renders a red error box
/// rather than one card missing a photo. The ID cards guarded the call with a
/// character-set heuristic, which rules out a filesystem path but not a payload
/// that is merely truncated or corrupt; the passport card had no guard at all.
///
/// Decoding also belongs out of `build`: `build` runs on every scroll frame and
/// re-decoding a DG2 portrait each time is real work. Here it happens once per
/// payload, in [initState] and again only when [base64] actually changes.
/// Large payloads decode in a background isolate on native platforms so mounting
/// a scanned card does not block the scroll or route animation.
///
/// Given a [width] or [height] it also decodes at no more than
/// [portraitDecodeEdge] pixels a side; without either, as in the full-screen
/// viewer, it keeps every pixel.
///
/// [placeholder] is shown when the payload is empty or will not decode, so a
/// document with no usable photo looks deliberately empty rather than broken.
class SafeBase64Image extends StatefulWidget {
  /// The largest sized portrait is the passport's 112 x 144, about 540 physical
  /// pixels tall on a 3.75x phone. The cap is fixed rather than measured so the
  /// launch warm-up, which has no layout, asks for the same decode.
  static const int portraitDecodeEdge = 640;

  static ResizeImage _portrait(Uint8List bytes) => ResizeImage(
    MemoryImage(bytes),
    width: portraitDecodeEdge,
    height: portraitDecodeEdge,
    policy: ResizeImagePolicy.fit,
  );

  // A small launch-only handoff, cleared after the first frame. Reusing the
  // provider also reuses the portrait it decoded into Flutter's cache.
  static final _prepared = <String, ResizeImage>{};

  static Future<ResizeImage?> prepare(String payload) async {
    if (payload.trim().isEmpty) return null;
    final bytes = payload.length <= 64 * 1024
        ? _decodeImagePayload(payload)
        : await compute(_decodeImagePayload, payload);
    if (bytes == null) return null;
    if (_prepared.length >= 4) _prepared.remove(_prepared.keys.first);
    return _prepared[payload] = _portrait(bytes);
  }

  static void clearPrepared() => _prepared.clear();

  const SafeBase64Image({
    super.key,
    required this.base64,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.placeholder,
  });

  final String base64;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? placeholder;

  @override
  State<SafeBase64Image> createState() => _SafeBase64ImageState();
}

class _SafeBase64ImageState extends State<SafeBase64Image> {
  ResizeImage? _image;
  int _decodeGeneration = 0;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(SafeBase64Image oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.base64 != widget.base64) _decode();
  }

  void _decode() {
    final int generation = ++_decodeGeneration;
    final String payload = widget.base64;
    _image = SafeBase64Image._prepared[payload];
    if (_image != null) return;
    // Avoid isolate setup for small portraits. A 64 KiB base64 string represents
    // about 48 KiB of compressed image data.
    if (payload.length <= 64 * 1024) {
      _setBytes(_decodeImagePayload(payload));
      return;
    }
    compute(
      _decodeImagePayload,
      payload,
      debugLabel: 'wallet-portrait-decode',
    ).then((Uint8List? bytes) {
      if (!mounted || generation != _decodeGeneration) return;
      setState(() => _setBytes(bytes));
    });
  }

  void _setBytes(Uint8List? bytes) =>
      _image = bytes == null ? null : SafeBase64Image._portrait(bytes);

  @override
  Widget build(BuildContext context) {
    final ResizeImage? image = _image;
    if (image == null) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: widget.placeholder,
      );
    }
    return Image(
      image: widget.width == null && widget.height == null
          ? image.imageProvider
          : image,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      // Decoding succeeded but the bytes may still not be a known image
      // format, which fails later, inside the codec.
      errorBuilder: (BuildContext context, Object _, StackTrace? _) => SizedBox(
        width: widget.width,
        height: widget.height,
        child: widget.placeholder,
      ),
    );
  }
}
