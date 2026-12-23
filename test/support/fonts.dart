import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kartommy/ui/glass.dart';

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
  for (final MapEntry(key: family, value: weights) in {
    'Barlow': ['Barlow-Medium', 'Barlow-SemiBold', 'Barlow-Bold'],
    'Barlow Semi Condensed': [
      'BarlowSemiCondensed-SemiBold',
      'BarlowSemiCondensed-Bold',
    ],
  }.entries) {
    final loader = FontLoader(family);
    for (final w in weights) {
      loader.addFont(
        File('assets/fonts/$w.ttf').readAsBytes().then(ByteData.sublistView),
      );
    }
    await loader.load();
  }
  await Glass.load();
}
