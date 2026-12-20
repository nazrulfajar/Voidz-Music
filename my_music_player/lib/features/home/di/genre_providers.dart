import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/genre_catalog.dart';

final genreLoaderProvider = Provider((ref) => loadGenreCatalog);
