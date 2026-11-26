import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/app/storage/local_backup_providers.dart';
import 'package:y300/features/comic/data/providers/comic_download_queue_providers.dart';
import 'package:y300/features/comic/domain/models/comic_download_queue_models.dart';

ComicDownloadQueueEntry _entry(ComicDownloadQueueStatus status) {
  final now = DateTime.utc(2026, 11, 26);
  return ComicDownloadQueueEntry(
    id: 1,
    comicId: 'comic-1',
    episodeId: 'ep-1',
    comicTitle: 'Comic',
    episodeTitle: 'Episode 1',
    status: status,
    completedImages: 0,
    totalImages: 10,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  test('restore guard blocks when comic download queue has active entries and allows failed-only or empty queue', () async {
    final downloadSnapshot = ValueNotifier<ComicDownloadQueueSnapshot>(
      ComicDownloadQueueSnapshot.empty,
    );
    addTearDown(downloadSnapshot.dispose);

    final container = ProviderContainer(
      overrides: [
        comicDownloadQueueSnapshotProvider.overrideWithValue(downloadSnapshot),
      ],
    );
    addTearDown(container.dispose);

    final guard = container.read(localBackupRestoreGuardProvider);
    expect(await guard.hasActiveBackgroundTasks(), isFalse);

    downloadSnapshot.value = ComicDownloadQueueSnapshot(
      entries: <ComicDownloadQueueEntry>[
        _entry(ComicDownloadQueueStatus.failed),
      ],
    );
    expect(await guard.hasActiveBackgroundTasks(), isFalse);

    downloadSnapshot.value = ComicDownloadQueueSnapshot(
      entries: <ComicDownloadQueueEntry>[
        _entry(ComicDownloadQueueStatus.running),
      ],
    );
    expect(await guard.hasActiveBackgroundTasks(), isTrue);

    downloadSnapshot.value = ComicDownloadQueueSnapshot(
      entries: <ComicDownloadQueueEntry>[
        _entry(ComicDownloadQueueStatus.pending),
      ],
    );
    expect(await guard.hasActiveBackgroundTasks(), isTrue);
  });
}
