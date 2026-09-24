import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Root app wrapped with Riverpod ProviderScope
  runApp(
    const ProviderScope(
      child: OctaneApp(),
    ),
  );
}
