import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the real fonts: the standard test font is far wider than a phone's.
Future<void> loadFonts() async {
  final folder =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  const fonts = {
    'Roboto': ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
    'MaterialIcons': ['MaterialIcons-Regular.otf'],
  };
  for (final MapEntry(key: family, value: files) in fonts.entries) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        File('$folder/$f').readAsBytes().then(ByteData.sublistView),
      );
    }
    await loader.load();
  }
}
