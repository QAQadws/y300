import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../test_support/localized_test_app.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:y300/core/media/image_display_provider.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/domain/services/image_cache_service.dart';
import 'package:y300/features/cache/presentation/services/default_forum_image_precache_service.dart';
import 'package:y300/features/cache/domain/services/forum_image_precache_service.dart';
import 'package:y300/features/cache/presentation/widgets/cached_library_image.dart';
import 'package:y300/features/cache/presentation/widgets/image_retry_placeholder.dart';
import 'package:y300/features/reader_shared/domain/continuous_image/continuous_image.dart';
import 'package:y300/features/reader_shared/domain/image_session/reader_image_session.dart';
import 'package:y300/features/reader_shared/presentation/services/reader_image_session_preload_coordinator.dart';
import 'package:y300/features/reader_shared/presentation/services/reader_image_session_store.dart';
import 'package:y300/features/reader_shared/presentation/widgets/reader_session_image.dart';

void main() {
  test('session entry upgrades from disk ready to decoded', () {
    final store = ReaderImageSessionStore();
    addTearDown(store.dispose);
    final item = _item();
    store.startSession(
      readerOwnerId: item.ownerId,
      generation: 4,
      items: [item],
    );
    final binding = store.bindingFor(item);
    final changes = <ReaderImageSessionStatus>[];
    binding.addListener(() => changes.add(binding.value.status));

    expect(
      store.applyPreloadResult(
        readerOwnerId: item.ownerId,
        itemId: item.id,
        generation: 4,
        sourceUrl: item.url,
        cacheKey: item.cacheKey,
        kind: ReaderImageSessionPreloadKind.disk,
        result: const ForumImagePrecacheResult(
          success: true,
          cacheKey: 'reader-cache-0',
          localPath: 'C:/cache/page.jpg',
        ),
      ),
      isTrue,
    );
    expect(binding.value.status, ReaderImageSessionStatus.diskReady);
    expect(binding.value.localPath, 'C:/cache/page.jpg');

    store.applyPreloadResult(
      readerOwnerId: item.ownerId,
      itemId: item.id,
      generation: 4,
      sourceUrl: item.url,
      cacheKey: item.cacheKey,
      kind: ReaderImageSessionPreloadKind.decoded,
      result: const ForumImagePrecacheResult(
        success: true,
        decoded: true,
        cacheKey: 'reader-cache-0',
        localPath: 'C:/cache/page.jpg',
      ),
    );

    expect(binding.value.status, ReaderImageSessionStatus.decoded);
    expect(binding.value.decoded, isTrue);
    expect(changes, <ReaderImageSessionStatus>[
      ReaderImageSessionStatus.diskReady,
      ReaderImageSessionStatus.decoded,
    ]);
  });

  test('stale generation cannot promote a new owner entry', () {
    final store = ReaderImageSessionStore();
    addTearDown(store.dispose);
    final item = _item();
    store.startSession(
      readerOwnerId: item.ownerId,
      generation: 1,
      items: [item],
    );
    store.startSession(
      readerOwnerId: 'new-owner',
      generation: 2,
      items: [item.copyWith(ownerId: 'new-owner', id: 'new-item')],
    );

    final applied = store.applyPreloadResult(
      readerOwnerId: item.ownerId,
      itemId: item.id,
      generation: 1,
      sourceUrl: item.url,
      cacheKey: item.cacheKey,
      kind: ReaderImageSessionPreloadKind.disk,
      result: const ForumImagePrecacheResult(
        success: true,
        cacheKey: 'reader-cache-0',
        localPath: 'C:/old/page.jpg',
      ),
    );

    expect(applied, isFalse);
    expect(store.generation, 2);
    expect(store.readerOwnerId, 'new-owner');
  });

  test('display and decoded preload use the same local provider key', () {
    final display = resolveDownscaledFileImageProvider(
      localPath: 'C:/cache/page.jpg',
      fit: BoxFit.contain,
      displaySize: const Size(320, 640),
      devicePixelRatio: 1,
    );
    final precache = defaultForumPrecacheImageProviderBuilder(
      localPath: 'C:/cache/page.jpg',
      fit: BoxFit.contain,
      expectedDisplaySize: const Size(320, 640),
      devicePixelRatio: 1,
    );

    expect(display, equals(precache));
  });

  testWidgets('ReaderSessionImage consumes a promoted local path', (
    tester,
  ) async {
    final directory = io.Directory.systemTemp.createTempSync(
      'reader-session-image-test-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final localFile = io.File('${directory.path}/page.png')
      ..writeAsBytesSync(base64Decode(_onePixelPngBase64));
    final store = ReaderImageSessionStore();
    addTearDown(store.dispose);
    final item = _item();
    store.startSession(
      readerOwnerId: item.ownerId,
      generation: 1,
      items: [item],
    );
    final binding = store.bindingFor(item);
    binding.promoteLocalPath(localFile.path);

    await tester.pumpWidget(
      LocalizedTestApp(
        home: ReaderSessionImage(
          sessionBinding: binding,
          cacheRequest: ImageCacheRequest(
            cacheKey: item.cacheKey,
            sourceUrl: item.url,
            ownerType: ImageCacheOwnerType.thread,
            ownerId: item.ownerId,
            role: ImageCacheRole.threadInline,
          ),
          fit: BoxFit.contain,
          expectedDisplaySize: const Size(320, 640),
          placeholder: const SizedBox(key: Key('session-placeholder')),
        ),
      ),
    );
    await tester.pump();

    final cachedImage = tester.widget<CachedLibraryImage>(
      find.byType(CachedLibraryImage),
    );
    expect(cachedImage.showDelayedLoadingIndicator, isTrue);
    expect(
      cachedImage.loadingIndicatorDelay,
      const Duration(milliseconds: 300),
    );
    expect(find.byType(Image), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).image, isA<ResizeImage>());
  });

  test('store tracks retry lifecycle, display failure, and failed indices', () {
    final store = ReaderImageSessionStore();
    addTearDown(store.dispose);
    final item = _item();
    store.startSession(
      readerOwnerId: item.ownerId,
      generation: 1,
      items: [item],
    );
    final binding = store.bindingFor(item, initialLocalPath: '/cache/bad.jpg');

    // Local decode failure clears the bad path and marks the item failed.
    expect(binding.markDisplayFailed(), isTrue);
    expect(binding.value.status, ReaderImageSessionStatus.failed);
    expect(binding.value.localPath, isNull);
    expect(store.failedItemIndices(), <int>[0]);

    // Begin retry increments retryToken and prevents duplicate starts.
    expect(
      store.beginRetry(
        readerOwnerId: item.ownerId,
        itemId: item.id,
        generation: 1,
      ),
      isTrue,
    );
    expect(binding.value.isRetrying, isTrue);
    expect(binding.value.retryToken, 1);
    expect(
      store.beginRetry(
        readerOwnerId: item.ownerId,
        itemId: item.id,
        generation: 1,
      ),
      isFalse,
    );

    // Late non-retry preload failure must not abort an active retry.
    expect(
      store.applyPreloadResult(
        readerOwnerId: item.ownerId,
        itemId: item.id,
        generation: 1,
        sourceUrl: item.url,
        cacheKey: item.cacheKey,
        kind: ReaderImageSessionPreloadKind.decoded,
        result: const ForumImagePrecacheResult(
          success: false,
          failureReason: 'stale_window_timeout',
        ),
        isRetry: false,
      ),
      isFalse,
    );
    expect(binding.value.isRetrying, isTrue);

    // Explicit retry failure returns to failed state and marks displayFailed.
    expect(
      store.applyPreloadResult(
        readerOwnerId: item.ownerId,
        itemId: item.id,
        generation: 1,
        sourceUrl: item.url,
        cacheKey: item.cacheKey,
        kind: ReaderImageSessionPreloadKind.decoded,
        result: const ForumImagePrecacheResult(
          success: false,
          failureReason: 'timeout',
        ),
        isRetry: true,
      ),
      isTrue,
    );
    expect(binding.value.isFailed, isTrue);
    expect(binding.value.isDisplayFailed, isTrue);
    expect(store.failedItemIndices(), <int>[0]);
  });

  testWidgets(
    'ReaderSessionImage hides retry button and shows delayed spinner while retrying',
    (tester) async {
      final directory = io.Directory.systemTemp.createTempSync(
        'reader-session-retry-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final localFile = io.File('${directory.path}/page.png')
        ..writeAsBytesSync(base64Decode(_onePixelPngBase64));
      final cacheService = _CountingFailingImageCacheService();
      final store = ReaderImageSessionStore();
      addTearDown(store.dispose);
      final item = _item();
      store.startSession(
        readerOwnerId: item.ownerId,
        generation: 1,
        items: [item],
      );
      final binding = store.bindingFor(item);
      var retryTaps = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageCacheServiceProvider.overrideWithValue(cacheService),
          ],
          child: LocalizedTestApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 480,
                child: ReaderSessionImage(
                  sessionBinding: binding,
                  cacheRequest: ImageCacheRequest(
                    cacheKey: item.cacheKey,
                    sourceUrl: item.url,
                    ownerType: ImageCacheOwnerType.thread,
                    ownerId: item.ownerId,
                    role: ImageCacheRole.threadInline,
                  ),
                  fit: BoxFit.contain,
                  expectedDisplaySize: const Size(320, 480),
                  placeholder: const SizedBox(key: Key('session-placeholder')),
                  errorPlaceholder: ImageRetryPlaceholder(
                    onRetry: () {
                      retryTaps += 1;
                      store.beginRetry(
                        readerOwnerId: item.ownerId,
                        itemId: item.id,
                        generation: 1,
                      );
                    },
                    retryButtonKey: const Key('session-retry-button'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initial load failed and displays retry button.
      expect(cacheService.ensureCalls, 1);
      expect(binding.value.status, ReaderImageSessionStatus.failed);
      expect(find.byKey(const Key('session-retry-button')), findsOneWidget);

      // Tapping retry immediately hides the retry button (cannot tap again)
      // and reveals the delayed spinner after 300ms.
      await tester.tap(find.byKey(const Key('session-retry-button')));
      await tester.pump();
      expect(retryTaps, 1);
      expect(find.byKey(const Key('session-retry-button')), findsNothing);
      expect(
        find.byKey(const Key('cached-library-image-loading-indicator')),
        findsNothing,
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const Key('cached-library-image-loading-indicator')),
        findsOneWidget,
      );

      // If retry fails, UI returns to retry placeholder without firing a
      // duplicate cache ensure call.
      store.finishRetryFailed(
        readerOwnerId: item.ownerId,
        itemId: item.id,
        generation: 1,
        failureReason: 'network',
      );
      await tester.pump();
      expect(find.byKey(const Key('session-retry-button')), findsOneWidget);
      expect(
        find.byKey(const Key('cached-library-image-loading-indicator')),
        findsNothing,
      );
      expect(cacheService.ensureCalls, 1);

      // Tapping retry again enters retrying and succeeds when localPath arrives.
      await tester.tap(find.byKey(const Key('session-retry-button')));
      await tester.pump();
      expect(retryTaps, 2);
      expect(find.byKey(const Key('session-retry-button')), findsNothing);

      store.applyPreloadResult(
        readerOwnerId: item.ownerId,
        itemId: item.id,
        generation: 1,
        sourceUrl: item.url,
        cacheKey: item.cacheKey,
        kind: ReaderImageSessionPreloadKind.decoded,
        result: ForumImagePrecacheResult(
          success: true,
          decoded: true,
          cacheKey: item.cacheKey,
          localPath: localFile.path,
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      expect(find.byKey(const Key('session-retry-button')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ReaderSessionImage preserves confirmed display failure across remount and reconciles external retryToken',
    (tester) async {
      final directory = io.Directory.systemTemp.createTempSync(
        'reader-session-unify-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final localFile = io.File('${directory.path}/page.png')
        ..writeAsBytesSync(base64Decode(_onePixelPngBase64));
      final cacheService = _CountingFailingImageCacheService();
      final store = ReaderImageSessionStore();
      addTearDown(store.dispose);
      final item = _item();
      store.startSession(
        readerOwnerId: item.ownerId,
        generation: 1,
        items: [item],
      );
      final binding = store.bindingFor(item);
      final request = ImageCacheRequest(
        cacheKey: item.cacheKey,
        sourceUrl: item.url,
        ownerType: ImageCacheOwnerType.comic,
        ownerId: item.ownerId,
        role: ImageCacheRole.comicPage,
      );

      Widget buildReaderImage({required int retryToken}) => ProviderScope(
        overrides: [imageCacheServiceProvider.overrideWithValue(cacheService)],
        child: LocalizedTestApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 480,
              child: ReaderSessionImage(
                sessionBinding: binding,
                cacheRequest: request,
                fit: BoxFit.contain,
                expectedDisplaySize: const Size(320, 480),
                placeholder: const SizedBox(key: Key('session-placeholder')),
                errorPlaceholder: ImageRetryPlaceholder(
                  onRetry: () {},
                  retryButtonKey: const Key('session-retry-button'),
                ),
                retryToken: retryToken,
              ),
            ),
          ),
        ),
      );

      // 1. Initial load fails and marks confirmed display failure in session store.
      await tester.pumpWidget(buildReaderImage(retryToken: 0));
      await tester.pumpAndSettle();
      expect(cacheService.ensureCalls, 1);
      expect(binding.value.isDisplayFailed, isTrue);
      expect(find.byKey(const Key('session-retry-button')), findsOneWidget);

      // 2. Unmount (simulating scrolling far away) and remount: UI restores
      // failure placeholder directly from session store without refetching.
      await tester.pumpWidget(const LocalizedTestApp(home: SizedBox.shrink()));
      await tester.pump();
      await tester.pumpWidget(buildReaderImage(retryToken: 0));
      await tester.pumpAndSettle();
      expect(cacheService.ensureCalls, 1);
      expect(find.byKey(const Key('session-retry-button')), findsOneWidget);

      // 3. External retryToken bump (e.g. comic automatic probe retry) clears
      // session failure, lifts failure backoff, and remounts CachedLibraryImage.
      cacheService.nextEnsureResult = CachedImageResult(
        success: true,
        cacheKey: item.cacheKey,
        localPath: localFile.path,
      );
      await tester.pumpWidget(buildReaderImage(retryToken: 1));
      await tester.pumpAndSettle();

      expect(cacheService.allowRetryCalls, 1);
      expect(cacheService.ensureCalls, 2);
      expect(binding.value.isDisplayFailed, isFalse);
      expect(binding.value.localPath, localFile.path);
      expect(
        binding.value.status,
        anyOf(
          ReaderImageSessionStatus.diskReady,
          ReaderImageSessionStatus.decoded,
        ),
      );
      expect(find.byType(Image), findsOneWidget);
      expect(find.byKey(const Key('session-retry-button')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ReaderSessionImage applies external retryToken bumped while row was recycled',
    (tester) async {
      final directory = io.Directory.systemTemp.createTempSync(
        'reader-session-recycled-retry-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final localFile = io.File('${directory.path}/page.png')
        ..writeAsBytesSync(base64Decode(_onePixelPngBase64));
      final cacheService = _CountingFailingImageCacheService();
      final store = ReaderImageSessionStore();
      addTearDown(store.dispose);
      final item = _item();
      store.startSession(
        readerOwnerId: item.ownerId,
        generation: 1,
        items: [item],
      );
      final binding = store.bindingFor(item);
      final request = ImageCacheRequest(
        cacheKey: item.cacheKey,
        sourceUrl: item.url,
        ownerType: ImageCacheOwnerType.comic,
        ownerId: item.ownerId,
        role: ImageCacheRole.comicPage,
      );

      Widget buildReaderImage({required int retryToken}) => ProviderScope(
        overrides: [imageCacheServiceProvider.overrideWithValue(cacheService)],
        child: LocalizedTestApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 480,
              child: ReaderSessionImage(
                sessionBinding: binding,
                cacheRequest: request,
                fit: BoxFit.contain,
                expectedDisplaySize: const Size(320, 480),
                placeholder: const SizedBox(key: Key('session-placeholder')),
                errorPlaceholder: ImageRetryPlaceholder(
                  onRetry: () {},
                  retryButtonKey: const Key('session-retry-button'),
                ),
                retryToken: retryToken,
              ),
            ),
          ),
        ),
      );

      // Initial mount fails -> confirmed display failure.
      await tester.pumpWidget(buildReaderImage(retryToken: 0));
      await tester.pumpAndSettle();
      expect(cacheService.ensureCalls, 1);
      expect(binding.value.isDisplayFailed, isTrue);

      // Recycle (unmount) before external retryToken advances to 1.
      await tester.pumpWidget(const LocalizedTestApp(home: SizedBox.shrink()));
      await tester.pump();

      // Remount with bumped external retryToken -> clears display failure and reloads.
      cacheService.nextEnsureResult = CachedImageResult(
        success: true,
        cacheKey: item.cacheKey,
        localPath: localFile.path,
      );
      await tester.pumpWidget(buildReaderImage(retryToken: 1));
      await tester.pumpAndSettle();

      expect(cacheService.allowRetryCalls, 1);
      expect(cacheService.ensureCalls, 2);
      expect(binding.value.isDisplayFailed, isFalse);
      expect(binding.value.localPath, localFile.path);
      expect(find.byType(Image), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _CountingFailingImageCacheService extends ImageCacheService
    implements ImageCacheFailureControl {
  int ensureCalls = 0;
  int allowRetryCalls = 0;
  CachedImageResult nextEnsureResult = CachedImageResult.failed;

  @override
  void allowRetry(ImageCacheRequest request) {
    allowRetryCalls += 1;
  }

  @override
  Future<CachedImageResult?> getCached(String cacheKey) async => null;

  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) async {
    ensureCalls += 1;
    return nextEnsureResult;
  }

  @override
  Future<int> calculateUsageBytes({bool includeProtected = false}) async => 0;

  @override
  Future<void> clearUnprotected() async {}

  @override
  Future<CachedImageResult> copyProtectedLocalFile(
    ImageCacheLocalCopyRequest request,
  ) async => CachedImageResult.failed;

  @override
  Future<void> pruneToLimit({required int maxBytes}) async {}
}

ContinuousImageItem _item({String ownerId = 'reader-owner'}) {
  return ContinuousImageItem(
    ownerId: ownerId,
    id: '$ownerId:item-0',
    url: 'https://img.test/page-0.jpg',
    cacheKey: 'reader-cache-0',
    index: 0,
    sourceKind: ContinuousImageSourceKind.threadImageReader,
  );
}

const _onePixelPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII=';
