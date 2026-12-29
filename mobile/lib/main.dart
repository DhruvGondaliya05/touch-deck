import 'package:flutter/material.dart';

void main() {
  runApp(const TouchDeckApp());
}

class TouchDeckApp extends StatelessWidget {
  const TouchDeckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Touch Deck',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const _PlaceholderHome(),
    );
  }
}

class _PlaceholderHome extends StatelessWidget {
  const _PlaceholderHome();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Touch Deck',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 8),
              Text('Milestone 0 ready', style: TextStyle(fontSize: 16)),
            ],
          ),
        ),
      ),
    );
  }
}
