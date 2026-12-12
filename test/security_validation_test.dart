import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:project_rescue/data/security_validation.dart';

Uint8List _png({int width = 4, int height = 4}) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

void _setUint32(Uint8List bytes, int offset, int value) {
  bytes[offset] = (value >> 24) & 0xFF;
  bytes[offset + 1] = (value >> 16) & 0xFF;
  bytes[offset + 2] = (value >> 8) & 0xFF;
  bytes[offset + 3] = value & 0xFF;
}

void main() {
  test('accepts valid PNG and JPEG uploads', () {
    expect(imageUploadProblem(_png()), isNull);

    final jpeg = Uint8List.fromList(
      img.encodeJpg(img.Image(width: 8, height: 6)),
    );
    expect(imageUploadProblem(jpeg), isNull);
  });

  test('rejects empty, unsupported, and oversized uploads', () {
    expect(imageUploadProblem(Uint8List(0)), isNotNull);
    expect(
      imageUploadProblem(
        Uint8List.fromList(<int>[0x4D, 0x5A, ...List<int>.filled(30, 0)]),
      ),
      isNotNull,
    );

    final png = _png();
    expect(imageUploadProblem(png, maxBytes: png.length - 1), isNotNull);
  });

  test('rejects polyglot images that carry active content', () {
    final png = _png();
    final payload = Uint8List.fromList(<int>[
      ...png,
      ...'<script>alert(1)</script>'.codeUnits,
    ]);

    expect(containsEmbeddedActiveContent(payload), isTrue);
    expect(imageUploadProblem(payload), isNotNull);
  });

  test('rejects decompression-bomb dimensions before decoding', () {
    final png = _png();
    _setUint32(png, 16, 20000);
    _setUint32(png, 20, 20000);

    expect(imageUploadProblem(png), isNotNull);
  });

  test('header check does not decode the whole file', () {
    final png = _png();
    final headerOnly = Uint8List.fromList(png.sublist(0, 16));

    expect(hasSupportedImageHeader(headerOnly), isTrue);
    expect(hasSupportedImageSignature(headerOnly), isFalse);
  });
}
