import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/core/persistence/app_database.dart';
import 'package:y300/features/cache/data/providers/cache_mutation_provider.dart';
import 'package:y300/features/cache/data/services/document_cache_service.dart';
import 'package:y300/features/cache/data/services/forum_home_snapshot_mirror.dart';
import 'package:y300/features/cache/data/services/parsed_snapshot_cache_service.dart';
import 'package:y300/features/cache/domain/models/document_cache_models.dart';
import 'package:y300/features/cache/domain/models/parsed_snapshot_cache_models.dart';

final documentCacheServiceProvider = Provider<DocumentCacheService>((ref) {
  // Building the forum client can precede database initialization in tests.
  // The service opens and memoizes its connection on the first cache operation.
  return LocalDocumentCacheService.lazy(
    () => AppDatabase.open(),
    mutationReporter: ref.watch(cacheMutationBusProvider),
  );
});

final forumHomeSnapshotMirrorProvider = Provider<ForumHomeSnapshotMirror>(
  (ref) => ForumHomeSnapshotMirror(),
);

final parsedSnapshotCacheServiceProvider = Provider<ParsedSnapshotCacheService>(
  (ref) {
    return LocalParsedSnapshotCacheService.lazy(
      () => AppDatabase.open(),
      mutationReporter: ref.watch(cacheMutationBusProvider),
      homeMirror: ref.watch(forumHomeSnapshotMirrorProvider),
    );
  },
);
