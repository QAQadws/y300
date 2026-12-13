import 'package:content_title_core/content_title_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/comic/data/services/comic_favorite_auto_refresh_coordinator.dart';
import 'package:y300/features/comic/domain/repositories/comic_repository.dart';
import 'package:y300/features/comic/domain/models/comic_models.dart';
import 'package:y300/features/comic/domain/services/comic_catalog_miss_policy.dart';
import 'package:y300/features/comic/domain/services/comic_duplicate_merge_service.dart';
import 'package:y300/features/comic/domain/services/comic_episode_refresh_service.dart';
import 'package:y300/features/favorites/data/services/favorite_sync_service.dart';
import 'package:y300/features/favorites/domain/models/favorite_cache_models.dart';
import 'package:y300/features/library_shared/domain/services/library_shelf_refresh_bus.dart';
import 'package:y300/features/thread/domain/thread_content_classifier.dart';

import '../test_support/favorite_sync_service_test_support.dart';

void main() {
  test(
    'first sync queues catalog miss search when comic tag is long-running',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 1,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '100', title: '[Fav] Long Comic EP 02'),
            ],
          ),
        },
      );
      final queue = FSSRecordingSearchQueue();
      final bus = LibraryShelfRefreshBus();
      addTearDown(bus.dispose);
      final signals = <LibraryShelfRefreshSignal>[];
      bus.signal.addListener(() {
        final signal = bus.signal.value;
        if (signal != null) {
          signals.add(signal);
        }
      });
      final coordinator = ComicFavoriteAutoRefreshCoordinator(
        refreshService: FSSBackfillRefreshService(
          catalogOutcome: const ComicEpisodeRefreshOutcome(
            source: ComicEpisodeRefreshSource.empty,
            links: <ComicEpisodeLink>[],
          ),
          searchOutcome: const ComicEpisodeRefreshOutcome(
            source: ComicEpisodeRefreshSource.search,
            links: <ComicEpisodeLink>[
              ComicEpisodeLink(
                url: 'thread-201-1-1.html',
                rawText: 'Episode 2',
              ),
            ],
            usedSearch: true,
          ),
        ),
        searchQueue: queue,
        refreshOutcomeApplier: fssDefaultRefreshOutcomeApplier(bus),
        shelfRefreshBus: bus,
        catalogMissPolicy: const DefaultComicCatalogMissPolicy(),
        titleAnalyzer: const PetitComicTitleAnalyzer(),
      );
      final service = fssService(
        remoteRepository: remote,
        localRepository: FSSMemoryLocalFavoriteRepository(),
        detailContextLoader: fssContextLoader(
          loadTagLookup: () async =>
              fssLookup(comicTagName: fssLongRunningTagName),
        ),
        comicIngestService: FSSFakeComicIngestService(),
        novelIngestService: FSSFakeNovelIngestService(),
        comicAutoRefreshCoordinator: coordinator,
        detailBatchLimit: 10,
      );

      await service.sync();

      // 旧路径在 bootstrapInitial 下走内联搜索；新路径下所有 catalog 未命中
      // 都走持久化等待队列，由 ForumSearchReadScheduler 控制节奏，并通过队列快照
      // 驱动通知栏。
      expect(queue.enqueuedRequests, hasLength(1));
      expect(
        signals.any(
          (signal) => signal.reason == 'favorite_comic_search_refresh_queued',
        ),
        isTrue,
      );
      expect(
        signals.any(
          (signal) =>
              signal.reason == 'favorite_comic_catalog_miss_search_skipped',
        ),
        isFalse,
      );
    },
  );

  test(
    'first sync skips catalog miss search for non long-running comic tag',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 1,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '100', title: '[Fav] Short Comic EP 02'),
            ],
          ),
        },
      );
      final queue = FSSRecordingSearchQueue();
      final bus = LibraryShelfRefreshBus();
      addTearDown(bus.dispose);
      final coordinator = ComicFavoriteAutoRefreshCoordinator(
        refreshService: FSSBackfillRefreshService(
          catalogOutcome: const ComicEpisodeRefreshOutcome(
            source: ComicEpisodeRefreshSource.empty,
            links: <ComicEpisodeLink>[],
          ),
        ),
        searchQueue: queue,
        refreshOutcomeApplier: fssDefaultRefreshOutcomeApplier(bus),
        shelfRefreshBus: bus,
        catalogMissPolicy: const DefaultComicCatalogMissPolicy(),
        titleAnalyzer: const PetitComicTitleAnalyzer(),
      );
      final service = fssService(
        remoteRepository: remote,
        localRepository: FSSMemoryLocalFavoriteRepository(),
        detailContextLoader: fssContextLoader(),
        comicIngestService: FSSFakeComicIngestService(),
        novelIngestService: FSSFakeNovelIngestService(),
        comicAutoRefreshCoordinator: coordinator,
        detailBatchLimit: 10,
      );

      await service.sync();

      expect(queue.enqueuedRequests, isEmpty);
    },
  );

  test(
    'comic auto refresh failure still marks favorite detail loaded',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 1,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '100', title: '漫画'),
            ],
          ),
        },
      );
      final bus = LibraryShelfRefreshBus();
      addTearDown(bus.dispose);
      final coordinator = ComicFavoriteAutoRefreshCoordinator(
        refreshService: const FSSThrowingRefreshService(),
        searchQueue: FSSRecordingSearchQueue(),
        refreshOutcomeApplier: fssDefaultRefreshOutcomeApplier(bus),
        shelfRefreshBus: bus,
        catalogMissPolicy: const DefaultComicCatalogMissPolicy(),
        titleAnalyzer: const PetitComicTitleAnalyzer(),
      );
      final local = FSSMemoryLocalFavoriteRepository();
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        detailContextLoader: fssContextLoader(),
        comicIngestService: FSSFakeComicIngestService(),
        novelIngestService: FSSFakeNovelIngestService(),
        comicAutoRefreshCoordinator: coordinator,
        detailBatchLimit: 10,
      );

      final result = await service.sync();

      expect(result.detailLoadedCount, 1);
      expect(local.records['100']?.contentKind, ThreadContentKind.comic);
      expect(local.records['100']?.workId, 'yamibo:100');
      expect(local.records['100']?.detailLoadedAt, isNotNull);
    },
  );

  test('background maintenance queues already-loaded comic favorites for auto refresh', () async {
    final local = FSSMemoryLocalFavoriteRepository(
      seedRecords: <FavoriteThreadCacheRecord>[
        fssCacheRecord(
          tid: '100',
          title: '[Fav] Backfill Comic EP 02',
          contentKind: ThreadContentKind.comic,
          workId: 'yamibo:100',
          detailLoadedAt: DateTime(2026, 1, 1),
          sourceTagName: fssLongRunningTagName,
        ),
      ],
    );
    final queue = FSSRecordingSearchQueue();
    final bus = LibraryShelfRefreshBus();
    addTearDown(bus.dispose);
    final coordinator = ComicFavoriteAutoRefreshCoordinator(
      refreshService: FSSBackfillRefreshService(
        catalogOutcome: const ComicEpisodeRefreshOutcome(
          source: ComicEpisodeRefreshSource.empty,
          links: <ComicEpisodeLink>[],
        ),
      ),
      searchQueue: queue,
      refreshOutcomeApplier: fssDefaultRefreshOutcomeApplier(bus),
      shelfRefreshBus: bus,
      catalogMissPolicy: const DefaultComicCatalogMissPolicy(),
      titleAnalyzer: const PetitComicTitleAnalyzer(),
    );
    final service = fssService(
      remoteRepository: FSSFakeFavoriteRepository(
        const <int, FavoriteThreadDirectoryData>{},
      ),
      localRepository: local,
      detailContextLoader: fssContextLoader(
        loadThreadDetail: (tid) =>
            throw StateError('detail should not be loaded'),
      ),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      comicAutoRefreshCoordinator: coordinator,
    );

    await service.runBackgroundMaintenance();

    expect(queue.enqueuedTitles, <String>['Backfill Comic']);
    expect(queue.enqueuedRequests.single.comicId, 'yamibo:100');
    expect(queue.enqueuedRequests.single.sourceTid, '100');
    expect(queue.enqueuedRequests.single.displayTitle, 'Backfill Comic');
    expect(queue.enqueuedRequests.single.sourceTitle, 'Backfill Comic');
    expect(await local.hasCompletedComicAutoRefreshBackfill(), isTrue);
  });

  test('background maintenance queues long-running comic by type id when tag name is missing', () async {
    final local = FSSMemoryLocalFavoriteRepository(
      seedRecords: <FavoriteThreadCacheRecord>[
        fssCacheRecord(
          tid: '100',
          title: '[Fav] Long Running Backfill EP 02',
          contentKind: ThreadContentKind.comic,
          workId: 'yamibo:100',
          sourceFid: '30',
          sourceTypeid: '69',
          sourceTagName: null,
          detailLoadedAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    final queue = FSSRecordingSearchQueue();
    final bus = LibraryShelfRefreshBus();
    addTearDown(bus.dispose);
    final coordinator = ComicFavoriteAutoRefreshCoordinator(
      refreshService: FSSBackfillRefreshService(
        catalogOutcome: const ComicEpisodeRefreshOutcome(
          source: ComicEpisodeRefreshSource.empty,
          links: <ComicEpisodeLink>[],
        ),
      ),
      searchQueue: queue,
      refreshOutcomeApplier: fssDefaultRefreshOutcomeApplier(bus),
      shelfRefreshBus: bus,
      catalogMissPolicy: const DefaultComicCatalogMissPolicy(),
      titleAnalyzer: const PetitComicTitleAnalyzer(),
    );
    final service = fssService(
      remoteRepository: FSSFakeFavoriteRepository(
        const <int, FavoriteThreadDirectoryData>{},
      ),
      localRepository: local,
      detailContextLoader: fssContextLoader(
        loadThreadDetail: (tid) =>
            throw StateError('detail should not be loaded'),
      ),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      comicAutoRefreshCoordinator: coordinator,
    );

    await service.runBackgroundMaintenance();

    expect(queue.enqueuedRequests, hasLength(1));
    expect(queue.enqueuedRequests.single.comicId, 'yamibo:100');
    expect(queue.enqueuedRequests.single.sourceTid, '100');
  });

  test('background maintenance leaves backfill unfinished when runner cannot execute backfill task', () async {
    final local = FSSMemoryLocalFavoriteRepository(
      seedRecords: <FavoriteThreadCacheRecord>[
        fssCacheRecord(
          tid: '100',
          title: '[Fav] Backfill Comic EP 02',
          contentKind: ThreadContentKind.comic,
          workId: 'yamibo:100',
          detailLoadedAt: DateTime(2026, 1, 1),
          sourceTagName: fssLongRunningTagName,
        ),
      ],
    );
    final service = fssService(
      remoteRepository: FSSFakeFavoriteRepository(
        const <int, FavoriteThreadDirectoryData>{},
      ),
      localRepository: local,
      detailContextLoader: fssContextLoader(
        loadThreadDetail: (tid) =>
            throw StateError('detail should not be loaded'),
      ),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      // Intentionally omit comicAutoRefreshCoordinator so the default runner
      // cannot execute ComicAutoRefreshBackfillTask.
    );

    await service.runBackgroundMaintenance();

    expect(await local.hasCompletedComicAutoRefreshBackfill(), isFalse);
  });

  test('background maintenance leaves backfill unfinished when no candidates exist', () async {
    final local = FSSMemoryLocalFavoriteRepository();
    final bus = LibraryShelfRefreshBus();
    addTearDown(bus.dispose);
    final coordinator = ComicFavoriteAutoRefreshCoordinator(
      refreshService: FSSBackfillRefreshService(
        catalogOutcome: const ComicEpisodeRefreshOutcome(
          source: ComicEpisodeRefreshSource.empty,
          links: <ComicEpisodeLink>[],
        ),
      ),
      searchQueue: FSSRecordingSearchQueue(),
      refreshOutcomeApplier: fssDefaultRefreshOutcomeApplier(bus),
      shelfRefreshBus: bus,
      catalogMissPolicy: const DefaultComicCatalogMissPolicy(),
      titleAnalyzer: const PetitComicTitleAnalyzer(),
    );
    final service = fssService(
      remoteRepository: FSSFakeFavoriteRepository(
        const <int, FavoriteThreadDirectoryData>{},
      ),
      localRepository: local,
      detailContextLoader: fssContextLoader(
        loadThreadDetail: (tid) =>
            throw StateError('detail should not be loaded'),
      ),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      comicAutoRefreshCoordinator: coordinator,
    );

    await service.runBackgroundMaintenance();

    expect(await local.hasCompletedComicAutoRefreshBackfill(), isFalse);
  });

  for (final recentAdd in <bool>[false, true]) {
    final operation = recentAdd ? 'recent add' : 'regular sync';
    test(
      '$operation awaits snapshot before completion and final notification',
      () async {
        final remote = FSSFakeFavoriteRepository(
          <int, FavoriteThreadDirectoryData>{
            1: fssPage(
              page: 1,
              totalCount: 1,
              items: <FavoriteThreadReference>[
                fssFavoriteThread(tid: '300', title: 'forum favorite'),
              ],
            ),
          },
        );
        final local = FSSMemoryLocalFavoriteRepository(
          snapshot: recentAdd
              ? const FavoriteSyncSnapshot(
                  syncKey: favoriteSyncKey,
                  remoteCount: 0,
                  localActiveCount: 0,
                )
              : null,
        );
        final storage = FSSGatedFavoriteSnapshotStorage();
        final bus = LibraryShelfRefreshBus();
        addTearDown(bus.dispose);
        final reasons = <String>[];
        bus.signal.addListener(() {
          final signal = bus.signal.value;
          if (signal != null) reasons.add(signal.reason);
        });
        final service = fssService(
          remoteRepository: remote,
          localRepository: local,
          downloadStorageService: storage,
          shelfRefreshBus: bus,
          governorFactory: FSSRecordingGovernor.new,
        );
        var settled = false;
        final pending =
            (recentAdd
                    ? service.syncRecentlyAddedThread(tid: '300')
                    : service.sync())
                .whenComplete(() {
                  settled = true;
                });

        await storage.writeStarted;

        expect((await local.getSyncSnapshot())?.status, 'ok');
        expect(settled, isFalse);
        expect(service.progress.value.isActive, isTrue);
        expect(reasons, isEmpty);
        expect(storage.snapshot?['schemaVersion'], 1);
        final threads = storage.snapshot!['threads'] as List<dynamic>;
        expect(threads.single['workId'], 'thread:300');

        storage.release();
        await pending;

        expect(
          service.progress.value.phase,
          FavoriteSyncProgressPhase.completed,
        );
        expect(reasons, <String>[
          recentAdd
              ? 'thread_favorite_recent_sync_completed'
              : 'favorite_sync_completed',
        ]);
      },
    );

    test(
      '$operation reports snapshot failure without final notification',
      () async {
        final remote = FSSFakeFavoriteRepository(
          <int, FavoriteThreadDirectoryData>{
            1: fssPage(
              page: 1,
              totalCount: 1,
              items: <FavoriteThreadReference>[
                fssFavoriteThread(tid: '300', title: 'forum favorite'),
              ],
            ),
          },
        );
        final local = FSSMemoryLocalFavoriteRepository(
          snapshot: recentAdd
              ? const FavoriteSyncSnapshot(
                  syncKey: favoriteSyncKey,
                  remoteCount: 0,
                  localActiveCount: 0,
                )
              : null,
        );
        final storage = FSSGatedFavoriteSnapshotStorage();
        final bus = LibraryShelfRefreshBus();
        addTearDown(bus.dispose);
        final service = fssService(
          remoteRepository: remote,
          localRepository: local,
          downloadStorageService: storage,
          shelfRefreshBus: bus,
          governorFactory: FSSRecordingGovernor.new,
        );
        final pending = recentAdd
            ? service.syncRecentlyAddedThread(tid: '300')
            : service.sync();
        await storage.writeStarted;
        final failure = StateError('snapshot storage unavailable');
        final checked = expectLater(pending, throwsA(same(failure)));

        storage.release(failure);
        await checked;

        expect(service.progress.value.phase, FavoriteSyncProgressPhase.failed);
        expect(local.syncFailureMessages, hasLength(1));
        expect(local.records['300']?.detailState, FavoriteDetailState.resolved);
        expect(bus.signal.value, isNull);
        expect(remote.requestedPages, <int>[1]);
      },
    );
  }

  test('writes favorites snapshot to download storage after sync', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 1,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '漫画'),
        ],
      ),
    });
    final storage = FSSFavoriteSnapshotStorageSpy();
    final service = fssService(
      remoteRepository: remote,
      localRepository: FSSMemoryLocalFavoriteRepository(),
      detailContextLoader: fssContextLoader(),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      downloadStorageService: storage,
      detailBatchLimit: 10,
    );

    await service.sync();

    expect(storage.snapshot?['remoteCount'], 1);
    final threads = storage.snapshot?['threads'] as List<dynamic>;
    expect(threads.single['tid'], '100');
    expect(threads.single['contentKind'], 'comic');
  });

  test(
    'first full sync runs comic duplicate merge once after details load',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 1,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '100', title: '漫画'),
            ],
          ),
        },
      );
      final duplicateRepository = FSSFakeDuplicateMergeRepository(
        groups: const <ComicDuplicateGroup>[
          ComicDuplicateGroup(
            comicIds: <String>{'yamibo:100', 'yamibo:old'},
            sharedTids: <String>{'100'},
          ),
        ],
      );
      final bus = LibraryShelfRefreshBus();
      addTearDown(bus.dispose);
      final reasons = <String>[];
      bus.signal.addListener(() {
        final signal = bus.signal.value;
        if (signal != null) {
          reasons.add(signal.reason);
        }
      });
      final service = fssService(
        remoteRepository: remote,
        localRepository: FSSMemoryLocalFavoriteRepository(),
        detailContextLoader: fssContextLoader(),
        comicIngestService: FSSFakeComicIngestService(),
        novelIngestService: FSSFakeNovelIngestService(),
        comicDuplicateMergeService: ComicDuplicateMergeService(
          repository: duplicateRepository,
        ),
        shelfRefreshBus: bus,
        detailBatchLimit: 10,
      );

      await service.sync();

      expect(duplicateRepository.mergeAllCallCount, 2);
      expect(duplicateRepository.mergeComicIds, isEmpty);
      expect(
        reasons,
        contains('favorite_first_sync_comic_duplicate_merge_completed'),
      );
      expect(bus.signal.value?.reason, 'favorite_sync_completed');
      expect(bus.signal.value?.source, LibraryMutationSource.favoriteSync);
    },
  );

  test('incremental comic detail stores merged target work id', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 2,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '新增漫画'),
          fssFavoriteThread(tid: '999', title: '旧收藏'),
        ],
      ),
    });
    final local = FSSMemoryLocalFavoriteRepository(
      snapshot: FavoriteSyncSnapshot(
        syncKey: favoriteSyncKey,
        remoteCount: 1,
        localActiveCount: 1,
        lastSyncedAt: DateTime(2026, 1, 1),
      ),
      seedRecords: <FavoriteThreadCacheRecord>[
        fssCacheRecord(
          tid: '999',
          title: '旧收藏',
          contentKind: ThreadContentKind.forum,
          workId: 'thread:999',
          detailLoadedAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    final duplicateRepository = FSSFakeDuplicateMergeRepository(
      groups: const <ComicDuplicateGroup>[
        ComicDuplicateGroup(
          comicIds: <String>{'yamibo:100', 'yamibo:old'},
          sharedTids: <String>{'100'},
        ),
      ],
    );
    final service = fssService(
      remoteRepository: remote,
      localRepository: local,
      detailContextLoader: fssContextLoader(),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      comicDuplicateMergeService: ComicDuplicateMergeService(
        repository: duplicateRepository,
      ),
      detailBatchLimit: 10,
    );

    final result = await service.sync();

    expect(result.mode, FavoriteSyncMode.incremental);
    expect(duplicateRepository.mergeAllCallCount, 0);
    expect(duplicateRepository.mergeComicIds, <String>['yamibo:100']);
    expect(local.records['100']?.workId, 'yamibo:old');
  });

  test('incremental comic detail keeps ingested work id when duplicate merge fails', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 2,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '新增漫画'),
          fssFavoriteThread(tid: '999', title: '旧收藏'),
        ],
      ),
    });
    final local = FSSMemoryLocalFavoriteRepository(
      snapshot: FavoriteSyncSnapshot(
        syncKey: favoriteSyncKey,
        remoteCount: 1,
        localActiveCount: 1,
        lastSyncedAt: DateTime(2026, 1, 1),
      ),
      seedRecords: <FavoriteThreadCacheRecord>[
        fssCacheRecord(
          tid: '999',
          title: '旧收藏',
          contentKind: ThreadContentKind.forum,
          workId: 'thread:999',
          detailLoadedAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    final service = fssService(
      remoteRepository: remote,
      localRepository: local,
      detailContextLoader: fssContextLoader(),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      comicDuplicateMergeService: const ComicDuplicateMergeService(
        repository: FSSThrowingDuplicateMergeRepository(),
      ),
      detailBatchLimit: 10,
    );

    final result = await service.sync();

    expect(result.detailLoadedCount, 1);
    expect(local.records['100']?.workId, 'yamibo:100');
    expect(local.records['100']?.detailLoadedAt, isNotNull);
  });

  test('recently added comic sync refreshes target thread and queues search on catalog miss', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 2,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '新收藏漫画'),
          fssFavoriteThread(tid: '999', title: '旧收藏'),
        ],
      ),
    });
    final local = FSSMemoryLocalFavoriteRepository(
      snapshot: FavoriteSyncSnapshot(
        syncKey: favoriteSyncKey,
        remoteCount: 1,
        localActiveCount: 1,
        lastSyncedAt: DateTime(2026, 1, 1),
      ),
      seedRecords: <FavoriteThreadCacheRecord>[
        fssCacheRecord(
          tid: '999',
          title: '旧收藏',
          contentKind: ThreadContentKind.forum,
          workId: 'thread:999',
          detailLoadedAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    final queue = FSSRecordingSearchQueue();
    final bus = LibraryShelfRefreshBus();
    addTearDown(bus.dispose);
    final reasons = <String>[];
    bus.signal.addListener(() {
      final signal = bus.signal.value;
      if (signal != null) {
        reasons.add(signal.reason);
      }
    });
    final coordinator = ComicFavoriteAutoRefreshCoordinator(
      refreshService: FSSBackfillRefreshService(
        catalogOutcome: const ComicEpisodeRefreshOutcome(
          source: ComicEpisodeRefreshSource.empty,
          links: <ComicEpisodeLink>[],
        ),
      ),
      searchQueue: queue,
      refreshOutcomeApplier: fssDefaultRefreshOutcomeApplier(bus),
      shelfRefreshBus: bus,
      catalogMissPolicy: const DefaultComicCatalogMissPolicy(),
      titleAnalyzer: const PetitComicTitleAnalyzer(),
    );
    final service = fssService(
      remoteRepository: remote,
      localRepository: local,
      detailContextLoader: fssContextLoader(),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      comicAutoRefreshCoordinator: coordinator,
      shelfRefreshBus: bus,
      detailBatchLimit: 10,
    );

    final result = await service.syncRecentlyAddedThread(tid: '100');

    expect(result.detailLoadedCount, 1);
    expect(queue.enqueuedRequests.single.comicId, 'yamibo:100');
    expect(local.records['100']?.contentKind, ThreadContentKind.comic);
    expect(local.records['100']?.detailLoadedAt, isNotNull);
    expect(reasons, contains('favorite_comic_search_refresh_queued'));
    expect(reasons, contains('thread_favorite_recent_sync_completed'));
    expect(bus.signal.value?.source, LibraryMutationSource.favoriteSync);
    expect(bus.signal.value?.payload['upsertedCount'], 2);
    expect(bus.signal.value?.payload['detailLoadedCount'], 1);
  });

  test(
    'recently added sync seeds target from detail when favorite list lags',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 1,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '999', title: '旧收藏'),
            ],
          ),
        },
      );
      final local = FSSMemoryLocalFavoriteRepository(
        snapshot: FavoriteSyncSnapshot(
          syncKey: favoriteSyncKey,
          remoteCount: 1,
          localActiveCount: 1,
          lastSyncedAt: DateTime(2026, 1, 1),
        ),
        seedRecords: <FavoriteThreadCacheRecord>[
          fssCacheRecord(
            tid: '999',
            title: '旧收藏',
            contentKind: ThreadContentKind.forum,
            workId: 'thread:999',
            detailLoadedAt: DateTime(2026, 1, 1),
          ),
        ],
      );
      final queue = FSSRecordingSearchQueue();
      final bus = LibraryShelfRefreshBus();
      addTearDown(bus.dispose);
      final coordinator = ComicFavoriteAutoRefreshCoordinator(
        refreshService: FSSBackfillRefreshService(
          catalogOutcome: const ComicEpisodeRefreshOutcome(
            source: ComicEpisodeRefreshSource.empty,
            links: <ComicEpisodeLink>[],
          ),
        ),
        searchQueue: queue,
        refreshOutcomeApplier: fssDefaultRefreshOutcomeApplier(bus),
        shelfRefreshBus: bus,
        catalogMissPolicy: const DefaultComicCatalogMissPolicy(),
        titleAnalyzer: const PetitComicTitleAnalyzer(),
      );
      var detailLoadCount = 0;
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        detailContextLoader: fssContextLoader(
          loadThreadDetail: (tid) async {
            detailLoadCount++;
            return ApiSuccess(fssDetailForTid(tid));
          },
        ),
        comicIngestService: FSSFakeComicIngestService(),
        novelIngestService: FSSFakeNovelIngestService(),
        comicAutoRefreshCoordinator: coordinator,
        shelfRefreshBus: bus,
        detailBatchLimit: 10,
      );

      final result = await service.syncRecentlyAddedThread(tid: '100');

      expect(remote.requestedPages, <int>[1]);
      expect(detailLoadCount, 1);
      expect(result.detailLoadedCount, 1);
      expect(local.records['100']?.title, '主题100');
      expect(local.records['100']?.remoteFavoriteId, isNull);
      expect(local.records['100']?.favoritedAt, isNull);
      expect(local.records['100']?.contentKind, ThreadContentKind.comic);
      expect(local.records['100']?.detailLoadedAt, isNotNull);
      expect(queue.enqueuedRequests.single.comicId, 'yamibo:100');
    },
  );

  test('capability insufficiency fails before thread cache mutation', () async {
    final remote = FSSInsufficientCapabilityFavoriteRepository(
      <int, FavoriteThreadDirectoryData>{
        1: fssPage(
          page: 1,
          totalCount: 1,
          items: <FavoriteThreadReference>[
            fssFavoriteThread(tid: '100', title: '主题'),
          ],
        ),
      },
    );
    final local = FSSMemoryLocalFavoriteRepository();
    final service = fssService(
      remoteRepository: remote,
      localRepository: local,
    );

    await expectLater(service.sync(), throwsStateError);

    expect(local.upsertCallCount, 0);
    expect(local.markRemovedCallCount, 0);
    expect(local.records, isEmpty);
  });

  test('cross-page duplicate tid fails before thread cache mutation', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 3,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '主题一'),
          fssFavoriteThread(tid: '200', title: '主题二'),
        ],
      ),
      2: fssPage(
        page: 2,
        totalCount: 3,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '200', title: '重复主题'),
        ],
      ),
    });
    final local = FSSMemoryLocalFavoriteRepository();
    final service = fssService(
      remoteRepository: remote,
      localRepository: local,
    );

    await expectLater(service.sync(), throwsStateError);

    expect(local.upsertCallCount, 0);
    expect(local.markRemovedCallCount, 0);
    expect(local.records, isEmpty);
  });

  test('pagination drift fails before thread cache mutation', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 3,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '主题一'),
          fssFavoriteThread(tid: '200', title: '主题二'),
        ],
      ),
      2: FavoriteThreadDirectoryData(
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '300', title: '主题三'),
        ],
        pagination: const FavoriteThreadPagination(
          currentPage: 2,
          pageSize: 3,
          totalItems: 3,
          totalPages: 1,
          hasPrevious: true,
          hasNext: false,
        ),
      ),
    });
    final local = FSSMemoryLocalFavoriteRepository();
    final service = fssService(
      remoteRepository: remote,
      localRepository: local,
    );

    await expectLater(service.sync(), throwsStateError);

    expect(local.upsertCallCount, 0);
    expect(local.markRemovedCallCount, 0);
    expect(local.records, isEmpty);
  });
}
