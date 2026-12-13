import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/favorites/domain/services/favorite_sync_request_governor.dart';
import 'package:y300/features/favorites/domain/services/favorite_parse_service.dart';
import 'package:y300/features/favorites/data/services/favorite_sync_service.dart';
import 'package:y300/features/favorites/domain/models/favorite_cache_models.dart';
import 'package:y300/features/favorites/domain/models/favorite_content_ingest.dart';
import 'package:y300/features/library_shared/domain/models/library_models.dart';
import 'package:y300/features/library_shared/domain/services/library_shelf_refresh_bus.dart';
import 'package:y300/features/thread/domain/thread_content_classifier.dart';

import '../test_support/favorite_sync_service_test_support.dart';

void main() {
  for (final removedWhileWaiting in [false, true]) {
    test(
      'historical maintenance yields between records and rechecks membership (removed=$removedWhileWaiting)',
      () async {
        final entered = Completer<void>(), release = Completer<void>();
        final events = <String>[];
        final local = FSSMemoryLocalFavoriteRepository(
          seedRecords: [
            for (final tid in ['100', '200'])
              fssCacheRecord(
                tid: tid,
                title: 'Historical comic',
                contentKind: ThreadContentKind.comic,
                workId: 'yamibo:$tid',
                detailLoadedAt: DateTime(2026, 1, 1),
              ),
            fssCacheRecord(
              tid: '300',
              title: 'Foreground',
              contentKind: ThreadContentKind.unknown,
            ),
          ],
        );
        final tasks = FSSControlledPostTasks((task) async {
          if (task is ComicAutoRefreshBackfillTask) {
            events.add('backfill${task.sourceTid}');
            if (task.sourceTid == '100') {
              entered.complete();
              await release.future;
            }
          }
        });
        final service = fssService(
          remoteRepository: FSSFakeFavoriteRepository(const {}),
          localRepository: local,
          postIngestTaskRunner: tasks,
          detailContextLoader: fssContextLoader(
            loadThreadDetail: (tid) async {
              events.add('detail$tid');
              if (removedWhileWaiting) await local.markRemovedByTids({'200'});
              return ApiSuccess(fssDetailForTid(tid));
            },
          ),
        );
        final maintenance = service.runBackgroundMaintenance();
        await entered.future;
        final foreground = service.parseThread(
          const FavoriteParseTarget(tid: '300'),
          isCurrent: () async => true,
        );
        release.complete();
        await Future.wait([maintenance, foreground]);
        expect(
          events,
          removedWhileWaiting
              ? ['backfill100', 'detail300']
              : ['backfill100', 'detail300', 'backfill200'],
        );
      },
    );
  }

  test(
    'first sync fetches all pages and ingests comic and novel details',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 3,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '100', title: '漫画'),
              fssFavoriteThread(tid: '200', title: '小说'),
            ],
          ),
          2: fssPage(
            page: 2,
            totalCount: 3,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '300', title: '普通帖'),
            ],
          ),
        },
      );
      final local = FSSMemoryLocalFavoriteRepository();
      final comicIngest = FSSFakeComicIngestService();
      final novelIngest = FSSFakeNovelIngestService();
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        detailContextLoader: fssContextLoader(),
        comicIngestService: comicIngest,
        novelIngestService: novelIngest,
        detailBatchLimit: 10,
      );

      final result = await service.sync();

      expect(remote.requestedPages, <int>[1, 2]);
      expect(result.mode, FavoriteSyncMode.fullDiff);
      expect(result.detailLoadedCount, 3);
      expect(comicIngest.upsertedTids, <String>['100']);
      expect(novelIngest.upsertedTids, <String>['200']);
      expect(local.records['300']?.contentKind, ThreadContentKind.forum);
    },
  );

  test(
    'first sync classifies empty postlist as a completed invalid detail',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 1,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '404', title: '失效收藏'),
            ],
          ),
        },
      );
      final local = FSSMemoryLocalFavoriteRepository();
      final comicIngest = FSSFakeComicIngestService();
      final novelIngest = FSSFakeNovelIngestService();
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        detailContextLoader: fssContextLoader(
          loadThreadDetail: (tid) async =>
              ApiSuccess(fssInvalidDetailForTid(tid)),
        ),
        comicIngestService: comicIngest,
        novelIngestService: novelIngest,
        detailBatchLimit: 10,
      );

      final result = await service.sync();

      expect(result.mode, FavoriteSyncMode.fullDiff);
      expect(result.detailLoadedCount, 1);
      expect(result.failedDetailTids, isEmpty);
      expect(local.records['404']?.detailState, FavoriteDetailState.invalid);
      expect(local.records['404']?.contentKind, ThreadContentKind.unknown);
      expect(local.records['404']?.workId, isNull);
      expect(comicIngest.upsertedTids, isEmpty);
      expect(novelIngest.upsertedTids, isEmpty);
    },
  );

  test(
    'incremental sync persists invalid detail without retrying it',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 2,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '404', title: '新增失效收藏'),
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
      var detailLoadCount = 0;
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        detailContextLoader: fssContextLoader(
          loadThreadDetail: (tid) async {
            detailLoadCount++;
            return ApiSuccess(fssInvalidDetailForTid(tid));
          },
        ),
        detailBatchLimit: 10,
      );

      final first = await service.sync();
      final second = await service.sync();

      expect(first.mode, FavoriteSyncMode.incremental);
      expect(first.failedDetailTids, isEmpty);
      expect(second.failedDetailTids, isEmpty);
      expect(local.records['404']?.detailState, FavoriteDetailState.invalid);
      expect(detailLoadCount, 1);
    },
  );

  test('recently added sync accepts an empty postlist as invalid', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 2,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '404', title: '刚收藏的失效帖'),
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
      detailContextLoader: fssContextLoader(
        loadThreadDetail: (tid) async =>
            ApiSuccess(fssInvalidDetailForTid(tid)),
      ),
      detailBatchLimit: 10,
    );

    final result = await service.syncRecentlyAddedThread(tid: '404');

    expect(result.failedDetailTids, isEmpty);
    expect(result.detailLoadedCount, 1);
    expect(local.records['404']?.detailState, FavoriteDetailState.invalid);
  });

  test(
    'first sync creates and uses bootstrap governor when snapshot is null',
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
      final governor = FSSRecordingGovernor();
      final local = FSSMemoryLocalFavoriteRepository();
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        governorFactory: () => governor,
        detailBatchLimit: 10,
      );

      await service.sync();

      expect(
        governor.kinds,
        containsAll(<FavoriteSyncRequestKind>[
          FavoriteSyncRequestKind.favoriteListPage,
          FavoriteSyncRequestKind.favoriteThreadDetail,
        ]),
      );
    },
  );

  test('incremental sync is also governed when snapshot exists', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 1,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '漫画'),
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
          tid: '100',
          title: '漫画',
          contentKind: ThreadContentKind.comic,
          workId: 'yamibo:100',
          detailLoadedAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    var created = 0;
    final service = fssService(
      remoteRepository: remote,
      localRepository: local,
      governorFactory: () {
        created++;
        return FSSRecordingGovernor();
      },
      detailBatchLimit: 10,
    );

    await service.sync();

    // Subsequent (incremental) sync must be paced too, to avoid IP bans:
    // it creates a governor and routes the favorite list request through it.
    expect(created, 1);
  });

  test(
    'syncRecentlyAddedThread is governed (paced) even when snapshot is null',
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
      final governor = FSSRecordingGovernor();
      final service = fssService(
        remoteRepository: remote,
        localRepository: FSSMemoryLocalFavoriteRepository(),
        governorFactory: () => governor,
        detailBatchLimit: 10,
      );

      await service.syncRecentlyAddedThread(tid: '100');

      // Manual recent-add must also be paced through the governor.
      expect(
        governor.kinds,
        containsAll(<FavoriteSyncRequestKind>[
          FavoriteSyncRequestKind.favoriteListPage,
          FavoriteSyncRequestKind.favoriteThreadDetail,
        ]),
      );
    },
  );

  test(
    'concurrent first sync joins single inflight run and governor',
    () async {
      final remote = FSSDelayedFavoriteRepository(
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
      var governorCreated = 0;
      final governor = FSSRecordingGovernor();
      final service = fssService(
        remoteRepository: remote,
        localRepository: FSSMemoryLocalFavoriteRepository(),
        governorFactory: () {
          governorCreated++;
          return governor;
        },
        detailBatchLimit: 10,
      );

      final first = service.sync();
      await remote.firstRequestStarted;
      final second = service.sync();
      remote.release();

      await Future.wait(<Future<FavoriteSyncResult>>[first, second]);

      expect(remote.requestedPages, <int>[1]);
      expect(governorCreated, 1);
      expect(
        governor.kinds
            .where((kind) => kind == FavoriteSyncRequestKind.favoriteListPage)
            .length,
        1,
      );
    },
  );

  test('sync starts a new run after previous inflight settles', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 1,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '漫画'),
        ],
      ),
    });
    final service = fssService(
      remoteRepository: remote,
      localRepository: FSSMemoryLocalFavoriteRepository(),
      detailBatchLimit: 10,
    );

    await service.sync();
    await service.sync();

    expect(remote.requestedPages, <int>[1, 1]);
  });

  test('remote list failure fails sync before detail ingestion', () async {
    final local = FSSMemoryLocalFavoriteRepository();
    final comicIngest = FSSFakeComicIngestService();
    final novelIngest = FSSFakeNovelIngestService();
    var detailLoadCount = 0;
    final service = fssService(
      remoteRepository: const FSSFailingFavoriteRepository('远端失败'),
      localRepository: local,
      detailContextLoader: fssContextLoader(
        loadThreadDetail: (tid) async {
          detailLoadCount++;
          return ApiSuccess(fssDetailForTid(tid));
        },
      ),
      comicIngestService: comicIngest,
      novelIngestService: novelIngest,
    );

    await expectLater(
      service.sync(),
      throwsA(
        isA<StateError>().having((error) => error.message, 'message', '远端失败'),
      ),
    );

    expect(detailLoadCount, 0);
    expect(comicIngest.upsertedTids, isEmpty);
    expect(novelIngest.upsertedTids, isEmpty);
    expect(local.syncFailureMessages, <String>['远端失败']);
  });

  test(
    'count decrease does full diff and removes disappeared module shelf items',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 1,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '100', title: '保留'),
            ],
          ),
        },
      );
      final local = FSSMemoryLocalFavoriteRepository(
        snapshot: FavoriteSyncSnapshot(
          syncKey: favoriteSyncKey,
          remoteCount: 2,
          localActiveCount: 2,
          lastSyncedAt: DateTime(2026, 1, 1),
        ),
        seedRecords: <FavoriteThreadCacheRecord>[
          fssCacheRecord(
            tid: '100',
            title: '保留',
            contentKind: ThreadContentKind.comic,
            workId: 'yamibo:100',
          ),
          fssCacheRecord(
            tid: '200',
            title: '移除',
            contentKind: ThreadContentKind.novel,
            workId: 'novel:49:200',
          ),
        ],
      );
      final novelIngest = FSSFakeNovelIngestService();
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        detailContextLoader: fssContextLoader(),
        comicIngestService: FSSFakeComicIngestService(),
        novelIngestService: novelIngest,
        detailBatchLimit: 10,
      );

      final result = await service.sync();

      expect(result.mode, FavoriteSyncMode.fullDiff);
      expect(result.removedRecords.map((record) => record.tid), <String>[
        '200',
      ]);
      expect(novelIngest.removedWorkIds, <String>['novel:49:200']);
    },
  );

  test(
    'removes disappeared shelf items via content ingest registry handlers',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 0,
            items: const <FavoriteThreadReference>[],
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
            tid: '100',
            title: '移除漫画',
            contentKind: ThreadContentKind.comic,
            workId: 'yamibo:100',
            detailLoadedAt: DateTime(2026, 1, 1),
          ),
        ],
      );
      final comicHandler = FSSSpyFavoriteContentIngestHandler(
        kind: ThreadContentKind.comic,
      );
      final registry = FSSSpyFavoriteContentIngestRegistry(
        comicHandler: comicHandler,
        novelHandler: FSSSpyFavoriteContentIngestHandler(
          kind: ThreadContentKind.novel,
        ),
        forumHandler: FSSSpyFavoriteContentIngestHandler(
          kind: ThreadContentKind.forum,
        ),
      );
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        contentIngestRegistry: registry,
        detailContextLoader: fssContextLoader(
          loadThreadDetail: (tid) =>
              throw StateError('detail should not be loaded during removal'),
        ),
        detailBatchLimit: 10,
      );

      await service.sync();

      expect(registry.requestedKinds, contains(ThreadContentKind.comic));
      expect(comicHandler.removedWorkIds, <String>['yamibo:100']);
    },
  );

  test('writes handler returned work id back to local favorite meta', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 1,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '漫画'),
        ],
      ),
    });
    final local = FSSMemoryLocalFavoriteRepository();
    final comicHandler = FSSSpyFavoriteContentIngestHandler(
      kind: ThreadContentKind.comic,
      ingestWorkIdBuilder: (request) => 'merged:${request.context.detail.tid}',
    );
    final registry = FSSSpyFavoriteContentIngestRegistry(
      comicHandler: comicHandler,
      novelHandler: FSSSpyFavoriteContentIngestHandler(
        kind: ThreadContentKind.novel,
      ),
      forumHandler: FSSSpyFavoriteContentIngestHandler(
        kind: ThreadContentKind.forum,
      ),
    );
    final service = fssService(
      remoteRepository: remote,
      localRepository: local,
      contentIngestRegistry: registry,
      detailContextLoader: fssContextLoader(),
      detailBatchLimit: 10,
    );

    final result = await service.sync();

    expect(result.detailLoadedCount, 1);
    expect(comicHandler.ingestedTids, <String>['100']);
    expect(local.records['100']?.workId, 'merged:100');
    expect(local.records['100']?.contentKind, ThreadContentKind.comic);
  });

  test(
    'detail failure does not block following missing records in same sync',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 2,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '100', title: '坏记录'),
              fssFavoriteThread(tid: '200', title: '小说'),
            ],
          ),
        },
      );
      final local = FSSMemoryLocalFavoriteRepository();
      final novelIngest = FSSFakeNovelIngestService();
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        detailContextLoader: fssContextLoader(
          loadThreadDetail: (tid) async {
            if (tid == '100') {
              return const ApiFailure<ThreadDetailData>(
                ApiError(type: ApiErrorType.network, message: '网络错误'),
              );
            }
            return ApiSuccess(fssDetailForTid(tid));
          },
        ),
        comicIngestService: FSSFakeComicIngestService(),
        novelIngestService: novelIngest,
        detailBatchLimit: 1,
      );

      final result = await service.sync();

      expect(result.failedDetailTids, <String>['100']);
      expect(result.detailLoadedCount, 1);
      expect(novelIngest.upsertedTids, <String>['200']);
      expect(local.records['100']?.detailLoadedAt, isNull);
      expect(local.records['200']?.detailLoadedAt, isNotNull);
    },
  );

  test(
    'novel metadata ingest failure remains missing and retries next sync',
    () async {
      final remote = FSSFakeFavoriteRepository(
        <int, FavoriteThreadDirectoryData>{
          1: fssPage(
            page: 1,
            totalCount: 1,
            items: <FavoriteThreadReference>[
              fssFavoriteThread(tid: '200', title: '小说'),
            ],
          ),
        },
      );
      final local = FSSMemoryLocalFavoriteRepository();
      final novelIngest = FSSFakeNovelIngestService(
        error: const FormatException('publisher id missing'),
      );
      final service = fssService(
        remoteRepository: remote,
        localRepository: local,
        novelIngestService: novelIngest,
      );

      final first = await service.sync();
      final second = await service.sync();

      expect(first.failedDetailTids, <String>['200']);
      expect(second.failedDetailTids, <String>['200']);
      expect(local.records['200']?.detailLoadedAt, isNull);
      expect(novelIngest.upsertedTids, <String>['200', '200']);
    },
  );

  test('emits list and detail progress during first full sync', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 3,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '100', title: '漫画'),
          fssFavoriteThread(tid: '200', title: '小说'),
        ],
      ),
      2: fssPage(
        page: 2,
        totalCount: 3,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '300', title: '普通帖'),
        ],
      ),
    });
    final service = fssService(
      remoteRepository: remote,
      localRepository: FSSMemoryLocalFavoriteRepository(),
      detailContextLoader: fssContextLoader(),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: FSSFakeNovelIngestService(),
      detailBatchLimit: 10,
    );
    final emitted = <FavoriteSyncProgress>[];
    void listener() {
      emitted.add(service.progress.value);
    }

    service.progress.addListener(listener);
    addTearDown(() => service.progress.removeListener(listener));

    await service.sync();

    expect(
      emitted.map((progress) => progress.phase),
      containsAll(<FavoriteSyncProgressPhase>[
        FavoriteSyncProgressPhase.fetchingList,
        FavoriteSyncProgressPhase.savingList,
        FavoriteSyncProgressPhase.loadingDetails,
        FavoriteSyncProgressPhase.completed,
      ]),
    );
    expect(
      emitted.any(
        (progress) =>
            progress.phase == FavoriteSyncProgressPhase.fetchingList &&
            progress.total == 2,
      ),
      isTrue,
    );
    final parsingProgress = emitted
        .where(
          (progress) =>
              progress.phase == FavoriteSyncProgressPhase.loadingDetails &&
              progress.subject == '漫画',
        )
        .toList(growable: false);
    expect(parsingProgress.first.subject, '漫画');
    expect(parsingProgress.first.current, 1);
    expect(parsingProgress.first.total, 3);
    expect(service.progress.value.isActive, isFalse);
  });

  test('novel metadata ingest notifies novel and favorite shelves', () async {
    final remote = FSSFakeFavoriteRepository(<int, FavoriteThreadDirectoryData>{
      1: fssPage(
        page: 1,
        totalCount: 1,
        items: <FavoriteThreadReference>[
          fssFavoriteThread(tid: '200', title: '小说'),
        ],
      ),
    });
    final novelIngest = FSSFakeNovelIngestService();
    final bus = LibraryShelfRefreshBus();
    addTearDown(bus.dispose);
    final signals = <LibraryShelfRefreshSignal>[];
    bus.signal.addListener(() {
      final signal = bus.signal.value;
      if (signal != null) {
        signals.add(signal);
      }
    });
    final service = fssService(
      remoteRepository: remote,
      localRepository: FSSMemoryLocalFavoriteRepository(),
      detailContextLoader: fssContextLoader(),
      comicIngestService: FSSFakeComicIngestService(),
      novelIngestService: novelIngest,
      shelfRefreshBus: bus,
      detailBatchLimit: 10,
    );

    await service.sync();

    expect(novelIngest.upsertedTids, <String>['200']);
    expect(
      signals.any(
        (signal) =>
            signal.reason == 'favorite_novel_refresh_completed' &&
            signal.modules.contains(LibraryModuleKey.novel) &&
            signal.modules.contains(LibraryModuleKey.favorite) &&
            signal.source == LibraryMutationSource.novelRefresh &&
            signal.workId == 'novel:49:200' &&
            signal.tid == '200',
      ),
      isTrue,
    );
    expect(bus.signal.value?.reason, 'favorite_sync_completed');
    expect(bus.signal.value?.source, LibraryMutationSource.favoriteSync);
    expect(bus.signal.value?.payload['upsertedCount'], 1);
    expect(bus.signal.value?.payload['removedCount'], 0);
    expect(bus.signal.value?.payload['detailLoadedCount'], 1);
  });
}
