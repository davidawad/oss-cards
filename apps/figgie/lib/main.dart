import 'package:material_ui/material_ui.dart';
import 'package:table_kit/table_kit.dart';

import 'app.dart';
import 'pages/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(FourSuitsApp(await App.launch()));
}

class FourSuitsApp extends StatelessWidget {
  const FourSuitsApp(this.app, {super.key});
  final App app;
  @override
  Widget build(BuildContext context) =>
      ShellApp(app, title: 'Market Suits', home: HomePage(app));
}
