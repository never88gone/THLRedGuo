import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:THLRedLook/core/js/hongguo_signing_config.dart';

void installSyntheticNativeSigningForTesting() {
  HongguoSigningConfig.setOverrideForTesting(
    id: base64Encode(List<int>.filled(9, 0x11)),
    material: base64Encode(List<int>.filled(32, 0x22)),
  );
}

void clearSyntheticNativeSigningForTesting() {
  HongguoSigningConfig.setOverrideForTesting();
}

String syntheticOfficialSource() =>
    '${File('assets/sources/hongguo.js').readAsStringSync()}\n'
    'globalThis.__hongguoLocalSign = function() { return {"x-medusa":"synthetic-signature"}; };\n';

void installSyntheticOfficialAsset() {
  rootBundle.evict('assets/sources/hongguo.js');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (message) async {
        final key = utf8.decode(
          message!.buffer.asUint8List(
            message.offsetInBytes,
            message.lengthInBytes,
          ),
        );
        if (key != 'assets/sources/hongguo.js') return null;
        return ByteData.sublistView(
          Uint8List.fromList(utf8.encode(syntheticOfficialSource())),
        );
      });
}
