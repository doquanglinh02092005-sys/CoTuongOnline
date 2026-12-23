import 'package:material_ui/material_ui.dart';

import 'app_shell.dart';
import 'services/app_services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final services = await AppServices.create();
  AppServices.instance = services;
  await services.auth.restore();

  runApp(const CoTuongApp());
}

class CoTuongApp extends StatelessWidget {
  const CoTuongApp({super.key});

  @override
  Widget build(BuildContext context) => const AppShell();
}
