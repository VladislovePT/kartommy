import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app_controller.dart';
import 'data/store.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = await getApplicationDocumentsDirectory();
  final app = AppController(Store(Directory('${documents.path}/kartommy')));
  await app.load();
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
    home: HomeScreen(app),
  );
}
