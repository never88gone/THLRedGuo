import 'dart:convert';
import 'dart:typed_data';

class HongguoSigningConfig {
  const HongguoSigningConfig._();

  static const String pinnedSourceSha256 = '';
  static const List<int> _mask = <int>[];
  static const List<int> _maskedId = <int>[];
  static const List<int> _maskedMaterial = <int>[];

  static ({String id, String material})? current() {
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
