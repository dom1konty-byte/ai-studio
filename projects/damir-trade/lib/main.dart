import 'package:material_ui/material_ui.dart';

void main() => runApp(const DisciploApp());

class DisciploApp extends StatelessWidget {
  const DisciploApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Disciplo',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.teal, brightness: Brightness.dark),
      ),
      home: const Scaffold(body: Center(child: Text('Disciplo'))),
    );
  }
}
