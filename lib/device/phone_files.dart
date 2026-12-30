import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// Moves files between the app and the rest of the phone, where the user says.
class PhoneFiles {
  const PhoneFiles();

  /// See SessionFiles.kt. It copies in pieces, while the file_selector for
  /// Android reads the whole file into memory.
  static const _android = MethodChannel('kartommy/files');

  /// On an iPhone the share sheet has "Save to Files", so it needs no button.
  bool get canSave => Platform.isAndroid;

  /// Lets the user choose a folder. False when they changed their mind.
  Future<bool> save(File file) async =>
      await _android.invokeMethod<bool>('save', {
        'path': file.path,
        'name': file.uri.pathSegments.last,
      }) ??
      false;

  /// Lets the user choose a file and copies it to [copy]. Null when they
  /// changed their mind. An iPhone only offers zips, or with [any] all files.
  Future<File?> pick(File copy, {bool any = false}) async {
    if (Platform.isAndroid) {
      await copy.parent.create(recursive: true);
      final picked = await _android.invokeMethod<bool>('open', {
        'path': copy.path,
      });
      return picked ?? false ? copy : null;
    }
    // Already a copy, made by iOS.
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          uniformTypeIdentifiers: [any ? 'public.data' : 'public.zip-archive'],
        ),
      ],
    );
    return file == null ? null : File(file.path);
  }

  Future<void> share(File file) => SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/zip')],
      // Where a tablet shows the list of apps.
      sharePositionOrigin: const Rect.fromLTWH(20, 80, 200, 80),
    ),
  );
}
