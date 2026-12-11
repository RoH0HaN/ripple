import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // ProviderScope stores the state of every Riverpod provider in the app.
  runApp(const ProviderScope(child: RippleApp()));
}