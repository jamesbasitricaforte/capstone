import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Hard ceiling for any image the app accepts from a user.
const int maxUploadImageBytes = 5 * 1000 * 1000;

/// Anything wider or taller than this is treated as a decompression bomb.
const int maxUploadImageDimension = 12000;

/// Total decoded pixel ceiling (40 megapixels).
const int maxUploadImagePixels = 40000000;

const List<String> _activeContentMarkers = <String>[
  '<script',
  '<!doctype html',
  '<html',
  '<iframe',
  '<svg',
  '<?php',
  'javascript:',
  'vbscript:',
  '#!/bin/',
];

bool isValidEmail(String value) {
  final email = value.trim();
  if (email.length > 254) return false;
  return RegExp(r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$")
      .hasMatch(email);
}

bool isStrongPassword(String value) {
  if (value.length < 8 || value.length > 128) return false;
  if (!value.contains(RegExp(r'[A-Z]'))) return false;
  if (!value.contains(RegExp(r'[a-z]'))) return false;
  if (!value.contains(RegExp(r'[0-9]'))) return false;
  return true;
}

String sanitizePlainText(String value, {int maxLength = 2000}) {
  final cleaned = value
      .trim()
      .replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]'), '')
      .replaceAll(RegExp(r'\s+'), ' ');
  return cleaned.length <= maxLength
      ? cleaned
      : cleaned.substring(0, maxLength);
}

bool containsUnsafeText(String value) {
  final lower = value.toLowerCase();
  return lower.contains('<script') ||
      lower.contains('javascript:') ||
      lower.contains('vbscript:') ||
      lower.contains('data:text/html') ||
      lower.contains('onerror=') ||
      lower.contains('onload=');
}

bool isValidPhone(String value) {
  final phone = value.trim();
  if (phone.isEmpty) return true;
  if (phone.length > 32) return false;
  return RegExp(r'^[+]?[0-9 ()-]+$').hasMatch(phone);
}

/// Checks only the leading bytes so a hostile file cannot force a full decode.
bool hasSupportedImageHeader(Uint8List bytes) {
  if (bytes.length < 12) return false;

  final isPng = bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A;
  final isJpeg =
      bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
  final isGif = (bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61);
  final isWebP = bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50;

  return isPng || isJpeg || isGif || isWebP;
}

bool hasSupportedImageSignature(Uint8List bytes) {
  if (!hasSupportedImageHeader(bytes)) return false;
  try {
    return img.decodeImage(bytes) != null;
  } on Object {
    return false;
  }
}

/// Detects "polyglot" uploads that are a valid image but also carry markup
/// or script payloads an attacker could try to have served or injected.
///
/// Only runs of 12+ printable ASCII characters are inspected so that random
/// compressed image data does not trigger false positives.
bool containsEmbeddedActiveContent(Uint8List bytes) {
  final run = StringBuffer();
  for (final byte in bytes) {
    if (byte >= 0x20 && byte <= 0x7E) {
      run.writeCharCode(byte);
      continue;
    }
    if (_runHasActiveMarker(run)) return true;
    run.clear();
  }
  return _runHasActiveMarker(run);
}

bool _runHasActiveMarker(StringBuffer run) {
  if (run.length < 12) return false;
  final text = run.toString().toLowerCase();
  return _activeContentMarkers.any(text.contains);
}

/// Returns a user-safe reason when [bytes] must not be accepted, or `null`
/// when the image passes signature, size, dimension, and content checks.
String? imageUploadProblem(
  Uint8List bytes, {
  int maxBytes = maxUploadImageBytes,
}) {
  if (bytes.isEmpty) return 'Choose a valid image.';
  if (bytes.length > maxBytes) {
    final limitMb = (maxBytes / 1000000).toStringAsFixed(1);
    return 'The image must be $limitMb MB or smaller.';
  }
  if (!hasSupportedImageHeader(bytes)) {
    return 'Choose a supported JPG, PNG, GIF, or WebP image.';
  }
  final size = _declaredImageSize(bytes);
  if (size == null || size.$1 <= 0 || size.$2 <= 0) {
    return 'This image could not be read safely.';
  }
  if (size.$1 > maxUploadImageDimension ||
      size.$2 > maxUploadImageDimension ||
      size.$1 * size.$2 > maxUploadImagePixels) {
    return 'This image has unsafe dimensions and was blocked.';
  }
  if (containsEmbeddedActiveContent(bytes)) {
    return 'This image contains embedded active content and was blocked.';
  }
  return null;
}

(int, int)? _declaredImageSize(Uint8List bytes) {
  if (_isPng(bytes) && bytes.length >= 24) {
    return (_readUint32(bytes, 16), _readUint32(bytes, 20));
  }
  if (_isGif(bytes) && bytes.length >= 10) {
    return (bytes[6] | bytes[7] << 8, bytes[8] | bytes[9] << 8);
  }
  if (_isJpeg(bytes)) return _jpegSize(bytes);
  if (_isWebP(bytes) && bytes.length >= 30) return _webpSize(bytes);
  return null;
}

bool _isPng(Uint8List bytes) =>
    bytes.length >= 8 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4E &&
    bytes[3] == 0x47;

bool _isGif(Uint8List bytes) =>
    bytes.length >= 6 && bytes[0] == 0x47 && bytes[1] == 0x49;

bool _isJpeg(Uint8List bytes) =>
    bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;

bool _isWebP(Uint8List bytes) =>
    bytes.length >= 12 &&
    bytes[0] == 0x52 &&
    bytes[1] == 0x49 &&
    bytes[2] == 0x46 &&
    bytes[3] == 0x46 &&
    bytes[8] == 0x57 &&
    bytes[9] == 0x45 &&
    bytes[10] == 0x42 &&
    bytes[11] == 0x50;

int _readUint32(Uint8List bytes, int offset) =>
    (bytes[offset] << 24) |
    (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) |
    bytes[offset + 3];

(int, int)? _jpegSize(Uint8List bytes) {
  var index = 2;
  while (index + 8 < bytes.length) {
    if (bytes[index] != 0xFF) {
      index++;
      continue;
    }
    var marker = bytes[index + 1];
    while (marker == 0xFF && index + 2 < bytes.length) {
      index++;
      marker = bytes[index + 1];
    }
    if (marker == 0xD8 || marker == 0xD9 || marker == 0xDA) return null;
    if (index + 3 >= bytes.length) return null;
    final length = (bytes[index + 2] << 8) | bytes[index + 3];
    if (length < 2) return null;
    final isStartOfFrame = marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC;
    if (isStartOfFrame) {
      if (index + 8 >= bytes.length) return null;
      final height = (bytes[index + 5] << 8) | bytes[index + 6];
      final width = (bytes[index + 7] << 8) | bytes[index + 8];
      return (width, height);
    }
    index += 2 + length;
  }
  return null;
}

(int, int)? _webpSize(Uint8List bytes) {
  final chunkType = String.fromCharCodes(bytes.sublist(12, 16));
  if (chunkType == 'VP8X' && bytes.length >= 30) {
    final width = 1 + (bytes[24] | bytes[25] << 8 | bytes[26] << 16);
    final height = 1 + (bytes[27] | bytes[28] << 8 | bytes[29] << 16);
    return (width, height);
  }
  if (chunkType == 'VP8 ' && bytes.length >= 30) {
    final width = (bytes[26] | bytes[27] << 8) & 0x3FFF;
    final height = (bytes[28] | bytes[29] << 8) & 0x3FFF;
    return (width, height);
  }
  if (chunkType == 'VP8L' && bytes.length >= 25) {
    final b0 = bytes[21];
    final b1 = bytes[22];
    final b2 = bytes[23];
    final b3 = bytes[24];
    final width = 1 + (((b1 & 0x3F) << 8) | b0);
    final height = 1 + (((b3 & 0x0F) << 10) | (b2 << 2) | ((b1 & 0xC0) >> 6));
    return (width, height);
  }
  return null;
}
