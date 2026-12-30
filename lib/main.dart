import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'app_controller.dart';
import 'data/store.dart';
import 'sync/sync_controller.dart';
import 'ui/glass.dart';
import 'ui/home_screen.dart';
import 'ui/licenses.dart';
import 'ui/theme.dart';
import 'ui/track_map.dart';
import 'update/updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  addLicenses();
  await Glass.load();
  final documents = await getApplicationDocumentsDirectory();
  final app = AppController(Store(Directory('${documents.path}/kartommy')));
  final sync = SyncController(
    app,
    app.store,
    isRecording: () => app.live != null,
  );
  app.sync = sync;
  final cache = await getTemporaryDirectory();
  app.updater = Updater(
    installed: (await PackageInfo.fromPlatform()).version,
    folder: Directory('${cache.path}/update'),
  );
  unawaited(app.updater!.tidy());
  await app.load();
  await sync.load();
  // Coming back to the app is a good moment to catch up.
  AppLifecycleListener(onResume: sync.changed);
  runApp(KarTommyApp(app));
}

class KarTommyApp extends StatelessWidget {
  const KarTommyApp(this.app, {super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'KarTommy',
    debugShowCheckedModeBanner: false,
    theme: karTommyTheme(),
    builder: (context, child) => ListenableBuilder(
      listenable: app,
      builder: (context, _) => GlassScope(
        full: app.fullGlass,
        child: MapStyleScope(style: app.mapStyle, child: child!),
      ),
    ),
    home: HomeScreen(app),
  );
}
