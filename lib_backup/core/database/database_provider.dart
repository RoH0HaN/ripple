import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// Created once in main.dart and shared with the whole app.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('Overridden in main.dart'),
);
