import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Flutter lists the licenses of the packages by itself. This adds the app's own
/// and those of what was copied into it. Called once, when the app starts.
void addLicenses() => LicenseRegistry.addLicense(() async* {
  const files = {
    'KarTommy': 'LICENSE.md',
    'Barlow font': 'assets/fonts/OFL.txt',
  };
  for (final MapEntry(key: name, value: file) in files.entries) {
    yield LicenseEntryWithLineBreaks([
      name,
    ], await rootBundle.loadString(file, cache: false));
  }
});

void showLicenses(BuildContext context, {String? version}) => showLicensePage(
  context: context,
  applicationName: 'KarTommy',
  applicationVersion: version,
  applicationLegalese:
      '© 2026 VladislovePT\nFree for noncommercial use. The parts made by '
      'others have their own licenses.',
);
