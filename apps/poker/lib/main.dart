import 'package:material_ui/material_ui.dart';
import 'package:table_kit/table_kit.dart';

import 'app.dart';
import 'pages/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(CardroomApp(await App.launch()));
}

class CardroomApp extends StatelessWidget {
  const CardroomApp(this.app, {super.key});
  final App app;
  @override
  Widget build(BuildContext context) =>
      ShellApp(app, title: 'OSS Poker', home: HomePage(app));
}
