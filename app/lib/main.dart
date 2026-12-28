import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import 'visor.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  runApp(const TotalAtril());
}

class TotalAtril extends StatelessWidget {
  const TotalAtril({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'TotalAtril',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xff0f766e)),
        home: const Visor(),
      );
}
