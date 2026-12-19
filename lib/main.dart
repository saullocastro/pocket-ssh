import 'package:material_ui/material_ui.dart';

import 'screens/host_list_screen.dart';

void main() {
  runApp(const PocketSshApp());
}

class PocketSshApp extends StatelessWidget {
  const PocketSshApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E7D32);
    return MaterialApp(
      title: 'Pocket SSH',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HostListScreen(),
    );
  }
}
