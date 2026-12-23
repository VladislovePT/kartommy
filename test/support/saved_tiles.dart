import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// A folder of z-x-y.jpg map pictures, for realistic screenshots.
const _tiles = String.fromEnvironment('TILES');

/// Map pictures from [_tiles] instead of the internet.
class SavedTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates c, TileLayer options) {
    final file = File('$_tiles/${c.z}-${c.x}-${c.y}.jpg');
    return file.existsSync()
        ? FileImage(file)
        : MemoryImage(TileProvider.transparentImage);
  }
}
