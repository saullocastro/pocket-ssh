import 'package:material_ui/material_ui.dart';

import 'screens/host_list_screen.dart';
import 'theme.dart';

void main() {
  runApp(const PocketSshApp());
}

class PocketSshApp extends StatelessWidget {
  const PocketSshApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pocket SSH',
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: const HostListScreen(),
    );
  }
}
