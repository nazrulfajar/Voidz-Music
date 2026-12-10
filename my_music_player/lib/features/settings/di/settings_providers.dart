import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/isar_provider.dart';
import '../data/repositories/settings_repository.dart';
import '../domain/repositories/settings_repository.dart';

/// Dependency-injection surface for the settings feature.
final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepositoryImpl(ref.watch(isarProvider));
});
