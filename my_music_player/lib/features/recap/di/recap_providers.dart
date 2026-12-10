import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/isar_provider.dart';
import '../data/repositories/recap_repository.dart';
import '../domain/repositories/recap_repository.dart';

/// Dependency-injection surface for the recap feature.
final recapRepositoryProvider = Provider<RecapRepository>((ref) {
  final isar = ref.read(isarProvider);
  return RecapRepositoryImpl(isar);
});
