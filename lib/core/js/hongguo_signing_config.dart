import 'dart:convert';

import 'package:flutter/foundation.dart';

class HongguoSigningConfig {
  const HongguoSigningConfig._();

  static const String pinnedSourceSha256 = '';
  static const List<int> _mask = <int>[];
  static const List<int> _maskedId = <int>[];
  static const List<int> _maskedMaterial = <int>[];

  static String? _testingOverrideId;
  static String? _testingOverrideMaterial;

  @visibleForTesting
  static void setOverrideForTesting({String? id, String? material}) {
    _testingOverrideId = id;
    _testingOverrideMaterial = material;
  }

  static ({String id, String material})? current() {
    final testId = _testingOverrideId;
    final testMaterial = _testingOverrideMaterial;
    if (testId != null &&
        testId.isNotEmpty &&
        testMaterial != null &&
        testMaterial.isNotEmpty) {
      return (id: testId, material: testMaterial);
    }
    if (_mask.isEmpty || _maskedId.isEmpty || _maskedMaterial.isEmpty) {
      return null;
    }
    return (
      id: base64Encode(_unmask(_maskedId, _mask)),
      material: base64Encode(_unmask(_maskedMaterial, _mask)),
    );
  }

  static Uint8List _unmask(List<int> encoded, List<int> mask) {
    final out = Uint8List(encoded.length);
    for (var i = 0; i < encoded.length; i++) {
      out[i] = encoded[i] ^ mask[i % mask.length];
    }
    return out;
  }
}
