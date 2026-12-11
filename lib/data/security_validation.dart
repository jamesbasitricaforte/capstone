import 'dart:typed_data';

import 'package:image/image.dart' as img;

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

bool hasSupportedImageSignature(Uint8List bytes) {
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

  return (isPng || isJpeg || isGif || isWebP) &&
      img.decodeImage(bytes) != null;
}
