import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' as riverpod_misc;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamibo_forum_client/yamibo_forum_client.dart' as forum_client;
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart'
    hide ThreadPostRatingsRepository;
import 'package:y300/core/data_source/api_result_data_read_adapter.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/core/network/cookie_store.dart';
import 'package:y300/core/network/webview_cookie_sync_service.dart';
import 'package:y300/core/network/yamibo_forum_client_provider.dart';
import 'package:y300/features/auth/application/auth_session_controller.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/forum_image_dimensions.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/domain/services/forum_image_dimension_index.dart';
import 'package:y300/features/cache/domain/services/forum_image_precache_service.dart';
import 'package:y300/features/cache/domain/services/image_cache_service.dart';
import 'package:y300/features/cache/domain/services/native_page_cache_invalidation_service.dart';
import 'package:y300/features/composer_shared/data/providers/composer_providers.dart';
import 'package:y300/features/composer_shared/data/services/composer_image_picker.dart';
import 'package:y300/features/composer_shared/domain/models/composer_attachment_models.dart';
import 'package:y300/features/composer_shared/domain/models/composer_draft_models.dart';
import 'package:y300/features/composer_shared/domain/repositories/composer_draft_repository.dart';
import 'package:y300/features/composer_shared/domain/services/composer_image_upload_coordinator.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/favorites/data/providers/favorite_directory_providers.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_driver.dart';
import 'package:y300/features/history/data/providers/history_providers.dart';
import 'package:y300/features/history/domain/models/history_models.dart';
import 'package:y300/features/history/domain/services/history_diagnostic_recorder.dart';
import 'package:y300/features/history/domain/services/history_visit_recorder.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/data/providers/novel_providers.dart';
import 'package:y300/features/novel/data/repositories/novel_repository.dart';
import 'package:y300/features/novel/domain/models/novel_reader_marks.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_conversion_mode.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter.dart';
import 'package:y300/features/reply/data/providers/reply_providers.dart';
import 'package:y300/features/tags/data/providers/tag_providers.dart';
import 'package:y300/features/tags/data/repositories/forum_tag_repository.dart';
import 'package:y300/features/tags/domain/forum_tag_lookup.dart';
import 'package:y300/features/tags/domain/forum_tag_models.dart';
import 'package:y300/features/thread/data/providers/thread_favorite_providers.dart';
import 'package:y300/features/thread/data/providers/thread_interaction_providers.dart';
import 'package:y300/features/thread/data/providers/thread_repository_providers.dart';
import 'package:y300/features/thread/data/repositories/thread_post_ratings_repository.dart';
import 'package:y300/features/thread/data/services/thread_post_locator.dart';
import 'package:y300/features/thread/domain/contracts/thread_body_reading_observer.dart';
import 'package:y300/features/thread/domain/models/thread_favorite_models.dart';
import 'package:y300/features/thread/domain/models/thread_image_reader_exit_result.dart';
import 'package:y300/features/thread/domain/services/thread_favorite_action_service.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/thread_image_reader_page.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/shared/widgets/app_popup_menu.dart';

import '../../../support/favorite_command_test_support.dart';
import '../../../test_support/localized_test_app.dart';

Future<void> sendThreadReplyFromComposer(
  WidgetTester tester,
  String message,
) async {
  await tester.tap(find.byKey(const Key('thread-detail-appbar-reply-button')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('reply-composer-quill-editor')), findsOneWidget);
  await tester.tap(find.byKey(const Key('reply-composer-source-button')));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const Key('reply-composer-message-input')),
    message,
  );
  await tester.pump();
  final send = find.byKey(const Key('reply-composer-send-button'));
  expect(tester.widget<IconButton>(send).onPressed, isNotNull);
  await tester.tap(send);
  await tester.pumpAndSettle();
}

final commentsCapabilities = ThreadPostCommentsReadCapabilities(
  values: DataCapabilitySet.supported(ThreadPostCommentsCapability.values),
);

forum_client.YamiboForumClient clientWithPagedComments(
  ThreadPostCommentsRepository repository,
) => forum_client.YamiboForumClient(
  config: forum_client.ForumClientConfig(
    siteOrigin: Uri.parse('https://bbs.example.test'),
    apiOrigin: Uri.parse('https://api.example.test/mobile/index.php'),
    userAgent: 'test',
    desktopUserAgent: 'test',
  ),
  network: UnusedForumNetwork(),
  sourcePlan: forum_client.ForumClientSourcePlan(postComments: repository),
);

final class FakePagedCommentsRepository
    implements ThreadPostCommentsRepository {
  FakePagedCommentsRepository(this._load);

  final Future<
    DataReadResult<ThreadPostCommentsPage, ThreadPostCommentsReadCapabilities>
  >
  Function(ThreadPostCommentsQuery)
  _load;
  final List<ThreadPostCommentsQuery> queries = [];

  @override
  ThreadPostCommentsSourceCapabilities get capabilities =>
      ThreadPostCommentsSourceCapabilities(
        values: DataCapabilitySet.supported(
          ThreadPostCommentsCapability.values,
        ),
      );

  @override
  Future<
    DataReadResult<ThreadPostCommentsPage, ThreadPostCommentsReadCapabilities>
  >
  load(
    ThreadPostCommentsQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.networkFirst,
  }) {
    queries.add(query);
    return _load(query);
  }
}

final class UnusedForumNetwork implements forum_client.ForumClientNetwork {
  @override
  Future<forum_client.ForumTransportResult<forum_client.ForumResponse<Object?>>>
  send(forum_client.ForumRequest request) {
    throw StateError('The comment repository should handle this read');
  }
}

ThreadDetailData threadNavigationTestData(int page, {required String pid}) =>
    ThreadDetailData(
      tid: '100',
      fid: '33',
      subject: 'Navigation fixture',
      author: 'Author',
      replies: 60,
      views: 1,
      currentPage: page,
      perPage: 20,
      lastPage: 4,
      posts: [
        ThreadPost(
          pid: pid,
          author: 'Author',
          authorId: '10',
          message: '<p>Verified body</p>',
          number: 21,
          isFirst: false,
          dateline: '',
        ),
      ],
    );

Widget buildThreadDetailTestApp(
  ThreadRepository repository, {
  ThreadReplyCommand? replyRepository,
  NovelRepository? novelRepository,
  ThreadFavoriteActionService? favoriteActionService,
  FakeThreadPostRatingInteraction? postRateInteraction,
  ThreadPostRatingsRepository? postRatingsRepository,
  FakeThreadPostCommentInteraction? postCommentInteraction,
  ThreadPollVoteCommand? pollVoteCommand,
  ForumTagDirectoryRepository? tagDirectoryRepository,
  ThreadPostLocator? threadPostLocator,
  NativePageCacheInvalidationService? pageCacheInvalidationService,
  ImageCacheService? imageCacheService,
  ForumImagePrecacheService? forumImagePrecacheService,
  ForumWebViewDriverFactory? forumWebViewDriverFactory,
  ForumHtmlReaderPreferencesRepository? forumHtmlReaderPreferencesRepository,
  HistoryVisitRecorder? historyVisitRecorder,
  HistoryDiagnosticRecorder? historyDiagnosticRecorder,
  List<riverpod_misc.Override> additionalOverrides =
      const <riverpod_misc.Override>[],
  Widget? home,
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: <riverpod_misc.Override>[
      ...threadDetailTestOverrides(
        repository,
        replyRepository: replyRepository,
        novelRepository: novelRepository,
        favoriteActionService: favoriteActionService,
        postRateInteraction: postRateInteraction,
        postRatingsRepository: postRatingsRepository,
        postCommentInteraction: postCommentInteraction,
        pollVoteCommand: pollVoteCommand,
        tagDirectoryRepository: tagDirectoryRepository,
        threadPostLocator: threadPostLocator,
        pageCacheInvalidationService: pageCacheInvalidationService,
        imageCacheService: imageCacheService,
        forumImagePrecacheService: forumImagePrecacheService,
        forumWebViewDriverFactory: forumWebViewDriverFactory,
        forumHtmlReaderPreferencesRepository:
            forumHtmlReaderPreferencesRepository,
        historyVisitRecorder: historyVisitRecorder,
        historyDiagnosticRecorder: historyDiagnosticRecorder,
      ),
      ...additionalOverrides,
    ],
    child: LocalizedTestApp(
      theme: theme,
      home: home ?? const ThreadDetailPage(tid: '100', subject: '测试主题'),
    ),
  );
}

List<riverpod_misc.Override> threadDetailTestOverrides(
  ThreadRepository repository, {
  ThreadReplyCommand? replyRepository,
  NovelRepository? novelRepository,
  ThreadFavoriteActionService? favoriteActionService,
  FakeThreadPostRatingInteraction? postRateInteraction,
  ThreadPostRatingsRepository? postRatingsRepository,
  FakeThreadPostCommentInteraction? postCommentInteraction,
  ThreadPollVoteCommand? pollVoteCommand,
  ForumTagDirectoryRepository? tagDirectoryRepository,
  ThreadPostLocator? threadPostLocator,
  NativePageCacheInvalidationService? pageCacheInvalidationService,
  ImageCacheService? imageCacheService,
  ForumImagePrecacheService? forumImagePrecacheService,
  ForumWebViewDriverFactory? forumWebViewDriverFactory,
  ForumHtmlReaderPreferencesRepository? forumHtmlReaderPreferencesRepository,
  HistoryVisitRecorder? historyVisitRecorder,
  HistoryDiagnosticRecorder? historyDiagnosticRecorder,
}) {
  return [
    historyVisitRecorderProvider.overrideWithValue(
      historyVisitRecorder ?? const NoopHistoryVisitRecorder(),
    ),
    historyDiagnosticRecorderProvider.overrideWithValue(
      historyDiagnosticRecorder ?? const NoopHistoryDiagnosticRecorder(),
    ),
    threadRepositoryProvider.overrideWithValue(repository),
    if (forumHtmlReaderPreferencesRepository != null)
      forumHtmlReaderPreferencesRepositoryProvider.overrideWithValue(
        forumHtmlReaderPreferencesRepository,
      ),
    imageCacheServiceProvider.overrideWithValue(
      imageCacheService ?? NoopImageCacheService(),
    ),
    if (forumImagePrecacheService != null)
      forumImagePrecacheServiceProvider.overrideWithValue(
        forumImagePrecacheService,
      ),
    nativePageCacheInvalidationServiceProvider.overrideWithValue(
      pageCacheInvalidationService ?? FakeNativePageCacheInvalidationService(),
    ),
    novelRepositoryProvider.overrideWithValue(
      novelRepository ?? FakeNovelRepository(),
    ),
    threadReplyCommandProvider.overrideWithValue(
      replyRepository ?? FakeThreadReplyCommand(),
    ),
    threadFavoriteActionServiceProvider.overrideWithValue(
      favoriteActionService ?? FakeThreadFavoriteActionService(),
    ),
    threadPostRatingPreparationProvider.overrideWithValue(
      postRateInteraction ?? FakeThreadPostRatingInteraction(),
    ),
    threadPostRatingCommandProvider.overrideWithValue(
      postRateInteraction ?? FakeThreadPostRatingInteraction(),
    ),
    threadPostRatingsRepositoryProvider.overrideWithValue(
      postRatingsRepository ?? FakeThreadPostRatingsRepository(),
    ),
    threadPostCommentPreparationProvider.overrideWithValue(
      postCommentInteraction ?? FakeThreadPostCommentInteraction(),
    ),
    threadPostCommentCommandProvider.overrideWithValue(
      postCommentInteraction ?? FakeThreadPostCommentInteraction(),
    ),
    threadPollVoteCommandProvider.overrideWithValue(
      pollVoteCommand ?? FakeThreadPollVoteCommand(),
    ),
    threadPostLocatorProvider.overrideWithValue(
      threadPostLocator ?? FakeThreadPostLocator(null),
    ),
    forumWebViewDriverFactoryProvider.overrideWith(
      (ref) => forumWebViewDriverFactory ?? FakeForumWebViewDriver.new,
    ),
    cookieStoreProvider.overrideWithValue(FakeCookieStore()),
    webViewCookieSyncServiceProvider.overrideWithValue(
      FakeWebViewCookieSyncService(),
    ),
    favoriteForumCommandProvider.overrideWithValue(FakeFavoriteForumCommand()),
    forumTagRepositoryProvider.overrideWithValue(FakeForumTagRepository()),
    forumTagDirectoryRepositoryProvider.overrideWithValue(
      tagDirectoryRepository ?? FakeForumTagDirectoryRepository(),
    ),
    composerDraftRepositoryProvider.overrideWithValue(
      MemoryComposerDraftRepository(),
    ),
    composerImagePickerProvider.overrideWithValue(NoopComposerImagePicker()),
    composerImageUploadCoordinatorProvider.overrideWithValue(
      NoopComposerImageUploadCoordinator(),
    ),
  ];
}

class RecordingHistoryVisitRecorder implements HistoryVisitRecorder {
  final List<HistoryVisitDraft> drafts = <HistoryVisitDraft>[];

  @override
  Future<void> record(HistoryVisitDraft draft) async {
    drafts.add(draft);
  }
}

class ThrowingHistoryVisitRecorder implements HistoryVisitRecorder {
  const ThrowingHistoryVisitRecorder();

  @override
  Future<void> record(HistoryVisitDraft draft) {
    throw StateError('history unavailable');
  }
}

class NoopHistoryVisitRecorder implements HistoryVisitRecorder {
  const NoopHistoryVisitRecorder();

  @override
  Future<void> record(HistoryVisitDraft draft) async {}
}

class RecordingHistoryDiagnostics implements HistoryDiagnosticRecorder {
  final List<String> skipReasons = <String>[];

  @override
  void recordQuery({
    required HistoryDiagnosticOutcome outcome,
    required int elapsedMs,
    required bool searching,
    int? itemCount,
    bool? hasMore,
    String? errorType,
  }) {}

  @override
  void recordSkip({
    required HistoryVisitSurface surface,
    required String reason,
  }) {
    skipReasons.add(reason);
  }

  @override
  void recordWrite({
    required HistoryTargetType targetType,
    required HistoryVisitSurface surface,
    required HistoryDiagnosticOutcome outcome,
    required int elapsedMs,
    String? errorType,
  }) {}
}

ThreadDetailData threadPostLoadingTestData(
  String tid,
  int page,
) => threadDetailTestData(
  tid: tid,
  currentPage: page,
  lastPage: 2,
  posts: [
    ThreadPost(
      pid: page == 1 ? '200' : '201',
      author: 'test',
      authorId: '1',
      number: page,
      isFirst: page == 1,
      message: '<p>body</p>',
      dateline: '',
      commentNextPage: 2,
      ratingSummary: ThreadPostRatingSummary(
        participantText: '1',
        scoreText: '+1',
        ratings: const [],
        viewAllUrl:
            'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=$tid&pid=${page == 1 ? '200' : '201'}',
      ),
    ),
  ],
);

ThreadDetailData threadDetailTestData({
  required String tid,
  required List<ThreadPost> posts,
  String subject = '测试主题',
  int currentPage = 1,
  int lastPage = 1,
}) {
  return ThreadDetailData(
    tid: tid,
    fid: '2',
    subject: subject,
    author: 'alice',
    replies: posts.length,
    views: 12,
    currentPage: currentPage,
    lastPage: lastPage,
    perPage: posts.length,
    posts: posts,
  );
}

class FakeForumHtmlReaderPreferencesRepository
    implements ForumHtmlReaderPreferencesRepository {
  FakeForumHtmlReaderPreferencesRepository(this.current);

  ForumHtmlReaderPreferences current;

  @override
  Future<ForumHtmlReaderPreferences> load() async => current;

  @override
  Future<void> save(ForumHtmlReaderPreferences preferences) async {
    current = preferences;
  }
}

class DelayedForumImageDimensions implements ForumImageDimensionIndex {
  final pending = Completer<ForumImageDimensions?>();
  final queriedSpecs = <ForumImageLoadSpec>[];

  @override
  Future<ForumImageDimensions?> getBySpec(ForumImageLoadSpec spec) {
    queriedSpecs.add(spec);
    return pending.future;
  }

  @override
  Future<ForumImageDimensions?> getLastKnownBySpec(ForumImageLoadSpec spec) =>
      getBySpec(spec);

  @override
  Future<void> recordDecodedDimensions({
    required ForumImageLoadSpec spec,
    required Size size,
  }) async {}
}

class NoopImageCacheService implements ImageCacheService {
  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) async {
    return CachedImageResult(
      success: true,
      cacheKey: request.cacheKey,
      localPath: io.File('assets/noavatar.png').absolute.path,
    );
  }

  @override
  Future<CachedImageResult?> getCached(String cacheKey) async => null;

  @override
  Future<CachedImageResult> copyProtectedLocalFile(
    ImageCacheLocalCopyRequest request,
  ) async {
    return CachedImageResult(
      success: true,
      cacheKey: request.cacheKey,
      localPath: request.sourcePath,
    );
  }

  @override
  Future<int> deleteByOwner({
    required ImageCacheOwnerType ownerType,
    required String ownerId,
  }) async {
    return 0;
  }

  @override
  Future<int> calculateUsageBytes({bool includeProtected = false}) async => 0;

  @override
  Future<void> pruneToLimit({required int maxBytes}) async {}

  @override
  Future<int> clearUnprotectedByRoles({
    required List<ImageCacheRole> roles,
  }) async {
    return 0;
  }

  @override
  Future<void> clearUnprotected() async {}
}

class RecordingImageCacheService extends NoopImageCacheService {
  final requests = <ImageCacheRequest>[];

  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) async {
    requests.add(request);
    return CachedImageResult(
      success: true,
      cacheKey: request.cacheKey,
      localPath: io.File('assets/noavatar.png').absolute.path,
    );
  }
}

class FailedThreadInlineImageCacheService extends NoopImageCacheService {
  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) {
    // This test controls layout metadata separately from image-byte loading.
    // A finite miss avoids asynchronous file decoding and its loading spinner.
    return request.role == ImageCacheRole.threadInline
        ? Future.value(CachedImageResult.failed)
        : super.ensureCached(request);
  }
}

class RecordingForumImagePrecacheService implements ForumImagePrecacheService {
  final decodedSpecs = <ForumImageLoadSpec>[];
  final diskSpecs = <ForumImageLoadSpec>[];

  @override
  Future<ForumImagePrecacheResult> ensureDiskCached(
    ForumImageLoadSpec spec,
  ) async {
    diskSpecs.add(spec);
    return const ForumImagePrecacheResult(success: true);
  }

  @override
  Future<ForumImagePrecacheResult> precacheDecoded({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    Size? expectedDisplaySize,
  }) async {
    decodedSpecs.add(spec);
    return const ForumImagePrecacheResult(success: true, decoded: true);
  }
}

class FakeNativePageCacheInvalidationService
    implements NativePageCacheInvalidationService {
  final invalidatedThreadIds = <String>[];
  final invalidatedForumDisplayIds = <String>[];
  var homeInvalidationCount = 0;

  @override
  Future<void> invalidateThread(String tid) async {
    invalidatedThreadIds.add(tid);
  }

  @override
  Future<void> invalidateForumDisplay(String fid) async {
    invalidatedForumDisplayIds.add(fid);
  }

  @override
  Future<void> invalidateForumHome() async {
    homeInvalidationCount++;
  }
}

ThreadPost threadTestPost({
  required String pid,
  required String author,
  required String authorId,
  required int number,
  required String message,
  bool isFirst = false,
  ThreadPostRatingSummary? ratingSummary,
}) {
  return ThreadPost(
    pid: pid,
    author: author,
    authorId: authorId,
    message: message,
    number: number,
    isFirst: isFirst,
    dateline: 'today',
    ratingSummary: ratingSummary,
  );
}

Finder popupMenuText(String text) {
  return find.descendant(
    of: find.byType(AppPopupMenuItem<String>),
    matching: find.text(text),
  );
}

Finder appBarTitleText(String text) {
  return find.descendant(
    of: find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(NavigationToolbar),
    ),
    matching: find.text(text),
  );
}

double centerDxOf(WidgetTester tester, Finder finder) {
  return tester.getCenter(finder).dx;
}

double contrastRatio(Color foreground, Color background) {
  final foregroundLuminance = foreground.computeLuminance();
  final backgroundLuminance = background.computeLuminance();
  final lighter = foregroundLuminance > backgroundLuminance
      ? foregroundLuminance
      : backgroundLuminance;
  final darker = foregroundLuminance > backgroundLuminance
      ? backgroundLuminance
      : foregroundLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}

Finder richTextContaining(String text) {
  return find.byWidgetPredicate((widget) {
    return widget is RichText && widget.text.toPlainText().contains(text);
  });
}

ThreadPost imageReturnPost(String message) => ThreadPost(
  pid: 'p1',
  author: 'alice',
  authorId: '1',
  message: message,
  number: 1,
  isFirst: true,
  dateline: 'today',
);

String imageReturnMessage({bool duplicateFirstPair = false}) => [
  for (var index = 0; index < 14; index++)
    '<img src="https://example.com/page-${duplicateFirstPair && index == 1 ? 0 : index}.jpg" width="300" height="180">',
  for (var index = 0; index < 20; index++) '<p>Remaining post text $index</p>',
].join();

ThreadRepository imageReturnRepository(String message) => FakeThreadRepository(
  (tid, page) async => ApiSuccess(
    threadDetailTestData(tid: tid, posts: [imageReturnPost(message)]),
  ),
);

Finder imageReturnBodyImage(int index, {bool skipOffstage = true}) =>
    find.byKey(
      Key('thread-post-html-first-readable-image-p1-$index'),
      skipOffstage: skipOffstage,
    );

ScrollableState imageReturnScrollable(WidgetTester tester) =>
    tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('thread-detail-list'), skipOffstage: false),
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false,
      ),
    );

Future<ThreadImageReaderPage> openImageReturnReader(
  WidgetTester tester,
  ThreadRepository repository, {
  int initialIndex = 0,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'reader_pref_mode': 'ltr',
  });
  tester.view.physicalSize = const Size(450, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    buildThreadDetailTestApp(
      repository,
      imageCacheService: FailedThreadInlineImageCacheService(),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  await tapVisibleTop(tester, imageReturnBodyImage(initialIndex));
  await pumpThreadUiTransition(tester);
  final reader = tester.widget<ThreadImageReaderPage>(
    find.byType(ThreadImageReaderPage),
  );
  expect(reader.onBeforeExit, isNotNull);
  return reader;
}

ThreadImageReaderExitResult imageReturnResult(
  ThreadImageReaderPage reader,
  int index,
) {
  final entry = reader.request.group.entries[index];
  return ThreadImageReaderExitResult(
    tid: reader.request.tid,
    pid: reader.request.pid,
    indexInPost: entry.indexInPost,
    cacheKey: entry.cacheKey,
    url: entry.url,
  );
}

Future<void> prepareImageReturn(
  WidgetTester tester,
  ThreadImageReaderPage reader,
  ThreadImageReaderExitResult result,
) async {
  var completed = false;
  final preparation = reader.onBeforeExit!(result).then(
    (_) => completed = true,
  );
  for (var attempt = 0; attempt < 20 && !completed; attempt++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(
    completed,
    isTrue,
    reason: 'Body positioning must finish within a bounded number of frames',
  );
  await preparation;
}

Future<void> readImageReturnPages(WidgetTester tester, int count) async {
  for (var index = 0; index < count; index++) {
    await tester.tapAt(
      tester.getCenter(find.byKey(const Key('shared-reader-right-tap-zone'))),
    );
    await tester.pump(const Duration(milliseconds: 330));
    await pumpThreadUiTransition(tester);
  }
  final pageView = tester.widget<PageView>(
    find.byKey(const Key('thread-image-reader-page-view')),
  );
  expect(pageView.controller!.page, closeTo(count, 0.01));
}

Future<void> pumpImageReturnTransition(WidgetTester tester) async {
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

/// Taps near a widget's visible top edge instead of its center.
///
/// `tester.tap` aims at the center, which lands outside the viewport whenever
/// the target is taller than the remaining space — `ensureVisible` only
/// guarantees partial visibility. Full-bleed post images hit that case.
Future<void> tapVisibleTop(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  final topLeft = tester.getTopLeft(finder);
  final size = tester.getSize(finder);
  final viewHeight =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final viewWidth =
      tester.view.physicalSize.width / tester.view.devicePixelRatio;
  final y = (topLeft.dy + 8).clamp(1.0, viewHeight - 1);
  final x = (topLeft.dx + size.width / 2).clamp(1.0, viewWidth - 1);
  await tester.tapAt(Offset(x, y));
}

Future<void> pumpThreadUiTransition(WidgetTester tester) async {
  // A post can keep remote media loading while navigation or a bottom sheet
  // has already finished animating. Bound the UI transition instead of
  // waiting for unrelated image streams to become idle.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> pumpThreadBodyUntil(
  WidgetTester tester,
  bool Function() ready,
) async {
  // Initial preferences and the selected runtime font resolve before body
  // publication; media visibility then needs the following layout frame.
  for (var frame = 0; frame < 30; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    if (ready()) return;
  }
  fail('Thread body did not become ready');
}

Future<void> longPressVisibleTop(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  final topLeft = tester.getTopLeft(finder);
  final size = tester.getSize(finder);
  final viewHeight =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final y = (topLeft.dy + 8).clamp(1.0, viewHeight - 1);
  final x = (topLeft.dx + size.width / 2).clamp(
    1.0,
    tester.view.physicalSize.width / tester.view.devicePixelRatio - 1,
  );
  await tester.longPressAt(Offset(x, y));
}

Future<void> openPostAction(
  WidgetTester tester, {
  required Key bodyKey,
  required Key actionKey,
}) async {
  await longPressVisibleTop(tester, find.byKey(bodyKey));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('thread-post-action-sheet')), findsOneWidget);
  await tapPostActionSheetItem(tester, actionKey);
}

Future<void> tapPostActionSheetItem(WidgetTester tester, Key key) async {
  final item = find.byKey(key);
  await tester.ensureVisible(item);
  await tester.pump();
  await tester.tap(item);
}

class FakeForumTagRepository implements ForumTagRepository {
  @override
  Future<ForumTagLookup> loadLookup() async {
    return ForumTagLookup(const <ForumBoardTagSet>[
      ForumBoardTagSet(
        fid: '30',
        name: '中文百合漫画区',
        tags: <ForumTagDefinition>[
          ForumTagDefinition(fid: '30', typeid: '398', name: '韩国漫画'),
          ForumTagDefinition(fid: '30', typeid: '65', name: '公告'),
        ],
      ),
      ForumBoardTagSet(
        fid: '49',
        name: '文学区',
        tags: <ForumTagDefinition>[
          ForumTagDefinition(fid: '49', typeid: '293', name: '原创'),
          ForumTagDefinition(fid: '49', typeid: '121', name: '公告'),
        ],
      ),
    ]);
  }
}

class FakeForumTagDirectoryRepository implements ForumTagDirectoryRepository {
  final List<ForumTagDirectoryQuery> requestedQueries =
      <ForumTagDirectoryQuery>[];

  @override
  ForumTagDirectorySourceCapabilities get capabilities =>
      ForumTagDirectorySourceCapabilities(
        values: DataCapabilitySet<ForumTagDirectoryCapability>.from(
          supported: const <ForumTagDirectoryCapability>[
            ForumTagDirectoryCapability.stableTagIdentity,
            ForumTagDirectoryCapability.orderedTopics,
            ForumTagDirectoryCapability.stableTopicIdentity,
            ForumTagDirectoryCapability.topicTitle,
            ForumTagDirectoryCapability.tagName,
            ForumTagDirectoryCapability.topicForum,
            ForumTagDirectoryCapability.topicReplyCount,
            ForumTagDirectoryCapability.topicViewCount,
            ForumTagDirectoryCapability.directionalPagination,
            ForumTagDirectoryCapability.totalPageCount,
          ],
        ),
        paginationPrecision: PaginationPrecision.exact,
      );

  @override
  Future<
    DataReadResult<ForumTagDirectoryData, ForumTagDirectoryReadCapabilities>
  >
  load(
    ForumTagDirectoryQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
  }) async {
    requestedQueries.add(query);
    return DataReadSuccess(
      data: const ForumTagDirectoryData(
        tag: ForumTagIdentity(id: '20674', name: '狱门抚子在此'),
        topics: <ForumTagTopicSummary>[
          ForumTagTopicSummary(
            tid: '549277',
            title: '狱门抚子在此 00',
            forumName: '中文百合漫画区',
            replyCount: 24,
            viewCount: 6111,
          ),
        ],
        pagination: ForumTagPagination(
          currentPage: 1,
          totalPages: 1,
          hasPrevious: false,
          hasNext: false,
        ),
      ),
      capabilities: capabilities.toReadCapabilities(),
      metadata: const DataReadMetadata.network(),
    );
  }
}

class FakeThreadFavoriteActionService implements ThreadFavoriteActionService {
  final DataCommandResult<ThreadFavoriteActionResult> result =
      const DataCommandApplied<ThreadFavoriteActionResult>(
        ThreadFavoriteActionResult(parseQueued: true, alreadyFavorited: false),
      );
  bool called = false;
  String? lastTid;

  @override
  Future<DataCommandResult<ThreadFavoriteActionResult>> favoriteThread({
    required String tid,
    String? title,
  }) async {
    called = true;
    lastTid = tid;
    return result;
  }
}

class FakeThreadPollVoteCommand implements ThreadPollVoteCommand {
  bool called = false;
  ThreadPollVoteSubmission? lastSubmission;
  DataCommandResult<ThreadPollVoteReceipt> result = const DataCommandApplied(
    ThreadPollVoteReceipt(fid: '33', tid: '100', optionIds: <String>['1']),
  );

  @override
  ThreadPollVoteCapabilities get capabilities => ThreadPollVoteCapabilities(
    values: DataCapabilitySet.supported(ThreadPollVoteCapability.values),
  );

  @override
  Future<DataCommandResult<ThreadPollVoteReceipt>> execute(
    ThreadPollVoteSubmission submission,
  ) async {
    called = true;
    lastSubmission = submission;
    return result;
  }
}

class FakeThreadPostLocator implements ThreadPostLocator {
  FakeThreadPostLocator(this.location);

  final ThreadPostLocation? location;
  int calls = 0;
  String? lastTid;
  String? lastPid;
  Uri? lastSourceUri;

  @override
  Future<ApiResult<ThreadPostLocation>> locate({
    required String tid,
    required String pid,
    required Uri sourceUri,
  }) async {
    calls++;
    lastTid = tid;
    lastPid = pid;
    lastSourceUri = sourceUri;
    final value = location;
    if (value == null) {
      return const ApiFailure<ThreadPostLocation>(
        ApiError(type: ApiErrorType.business, message: '测试未配置楼层定位'),
      );
    }
    return ApiSuccess<ThreadPostLocation>(value);
  }
}

class FakeCookieStore extends CookieStore {
  @override
  Future<Map<String, String>> readCookieMap(Uri uri) async {
    return const <String, String>{};
  }

  @override
  Future<void> saveCookies(Uri uri, Map<String, String> cookies) async {}
}

class FakeWebViewCookieJar implements WebViewCookieJar {
  @override
  Future<void> clear() async {}

  @override
  Future<Map<String, String>> readCookies(Uri uri) async {
    return const <String, String>{};
  }

  @override
  Future<void> writeCookies(Uri uri, Map<String, String> cookies) async {}
}

class FakeWebViewCookieSyncService extends WebViewCookieSyncService {
  FakeWebViewCookieSyncService()
    : super(cookieJar: FakeWebViewCookieJar(), cookieStore: FakeCookieStore());

  @override
  Future<Map<String, String>> syncToStore(
    Uri uri, {
    bool Function()? isCurrent,
  }) async {
    return const <String, String>{};
  }

  @override
  Future<void> clearWebViewCookies() async {}
}

class FakeForumWebViewDriver implements ForumWebViewDriver {
  final List<Uri> loadedUris = <Uri>[];
  ForumWebViewBootstrapConfig? bootstrapConfig;
  ForumWebViewCallbacks? _callbacks;

  @override
  Widget buildWidget({Key? key}) {
    return SizedBox.expand(key: key);
  }

  @override
  Future<bool> canGoBack() async {
    return false;
  }

  @override
  Future<bool> clearCookies() async {
    return true;
  }

  @override
  Future<String?> getTitle() async {
    return '个人资料';
  }

  @override
  Future<void> goBack() async {}

  @override
  Future<void> initialize({
    required ForumWebViewCallbacks callbacks,
    required ForumWebViewBootstrapConfig bootstrapConfig,
  }) async {
    _callbacks = callbacks;
    this.bootstrapConfig = bootstrapConfig;
  }

  @override
  Future<void> load(Uri uri, {Map<String, String> headers = const {}}) async {
    loadedUris.add(uri);
    _callbacks?.onPageStarted(uri.toString());
    _callbacks?.onProgress(100);
    await _callbacks?.onPageFinished(uri.toString());
  }

  @override
  Future<ForumWebViewCapabilityProfile> probeCapabilities() async {
    return const ForumWebViewCapabilityProfile(
      documentStartMode: ForumWebViewDocumentStartMode.reliable,
      supportsContentBlockers: false,
      supportsTransparentBackground: true,
      supportsPlatformScrollTuning: true,
      supportsCookieHooks: true,
      supportsPageCommitVisible: true,
    );
  }

  @override
  Future<void> reload() async {}

  @override
  Future<void> runJavaScript(String script) async {}

  @override
  Future<Object?> runJavaScriptReturningResult(String script) async {
    return null;
  }

  @override
  Future<void> seedCookies({
    required String domain,
    required Map<String, String> cookies,
    String path = '/',
  }) async {}
}

class FakeThreadPostRatingInteraction
    implements ThreadPostRatingPreparationRepository, ThreadPostRatingCommand {
  ThreadPostRatingPreparationRequest? loadedRequest;
  ThreadPostRatingSubmission? lastSubmission;

  @override
  ThreadPostRatingCapabilities get capabilities => ThreadPostRatingCapabilities(
    values: DataCapabilitySet.supported(ThreadPostRatingCapability.values),
  );

  @override
  Future<
    DataReadResult<ThreadPostRatingPreparation, ThreadPostRatingCapabilities>
  >
  load(ThreadPostRatingPreparationRequest request) async {
    loadedRequest = request;
    return DataReadSuccess(
      data: ThreadPostRatingPreparation(
        tid: request.tid,
        pid: request.pid,
        dimensions: const <ThreadPostRatingDimension>[
          ThreadPostRatingDimension(
            id: 'score1',
            label: '积分',
            minimum: 0,
            maximum: 5,
            initialScore: 0,
            todayRemaining: 10,
          ),
        ],
        reasonSuggestions: const <String>['我很赞同', '精品文章'],
        notificationPolicy: ThreadPostRatingNotificationPolicy.optional,
        notifyAuthorByDefault: false,
        token: const FakeRatingToken(),
      ),
      capabilities: capabilities,
      metadata: const DataReadMetadata.network(),
    );
  }

  @override
  Future<DataCommandResult<ThreadPostRatingReceipt>> execute(
    ThreadPostRatingSubmission submission,
  ) async {
    lastSubmission = submission;
    return DataCommandApplied(
      ThreadPostRatingReceipt(
        tid: submission.preparation.tid,
        pid: submission.preparation.pid,
      ),
    );
  }
}

final class FakeRatingToken implements ThreadPostRatingPreparationToken {
  const FakeRatingToken();
}

class FakeThreadPostRatingsRepository implements ThreadPostRatingsRepository {
  FakeThreadPostRatingsRepository({
    List<ApiResult<ThreadPostRatingDetails>> results =
        const <ApiResult<ThreadPostRatingDetails>>[],
  }) : _results = List<ApiResult<ThreadPostRatingDetails>>.from(results);

  final List<ApiResult<ThreadPostRatingDetails>> _results;
  int loadCount = 0;
  String? loadedUrl;

  @override
  Future<ApiResult<ThreadPostRatingDetails>> loadAll(String viewAllUrl) async {
    loadCount += 1;
    loadedUrl = viewAllUrl;
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (_results.isNotEmpty) {
      return _results.removeAt(0);
    }
    return const ApiSuccess<ThreadPostRatingDetails>(
      ThreadPostRatingDetails(
        participantCount: 2,
        totalScoreText: '积分 +5 点',
        ratings: <ThreadPostRating>[
          ThreadPostRating(
            userName: '子子子车',
            userId: '736594',
            score: '+2',
            reason: '我很赞同',
          ),
          ThreadPostRating(
            userName: '完整评分用户',
            score: '+3',
            reason: '补充评分',
            dateline: '2026-7-24 10:00',
          ),
        ],
      ),
    );
  }
}

class ControlledThreadPostRatingsRepository
    implements ThreadPostRatingsRepository {
  final _result = Completer<ApiResult<ThreadPostRatingDetails>>();
  int loadCount = 0;

  @override
  Future<ApiResult<ThreadPostRatingDetails>> loadAll(String viewAllUrl) {
    loadCount += 1;
    return _result.future;
  }

  void completeSuccess() {
    _result.complete(
      const ApiSuccess<ThreadPostRatingDetails>(
        ThreadPostRatingDetails(
          participantCount: 2,
          totalScoreText: '积分 +5 点',
          ratings: <ThreadPostRating>[
            ThreadPostRating(userName: '预览用户', score: '+2', reason: '预览理由'),
            ThreadPostRating(userName: '完整评分用户', score: '+3', reason: '补充评分'),
          ],
        ),
      ),
    );
  }
}

class FakeThreadPostCommentInteraction
    implements
        ThreadPostCommentPreparationRepository,
        ThreadPostCommentCommand {
  ThreadPostCommentPreparationRequest? loadedRequest;
  ThreadPostCommentSubmission? lastSubmission;

  @override
  ThreadPostCommentCapabilities get capabilities =>
      ThreadPostCommentCapabilities(
        values: DataCapabilitySet.supported(ThreadPostCommentCapability.values),
      );

  @override
  Future<
    DataReadResult<ThreadPostCommentPreparation, ThreadPostCommentCapabilities>
  >
  load(ThreadPostCommentPreparationRequest request) async {
    loadedRequest = request;
    return DataReadSuccess(
      data: ThreadPostCommentPreparation(
        tid: request.tid,
        pid: request.pid,
        maxLength: 200,
        token: const FakeCommentToken(),
      ),
      capabilities: capabilities,
      metadata: const DataReadMetadata.network(),
    );
  }

  @override
  Future<DataCommandResult<ThreadPostCommentReceipt>> execute(
    ThreadPostCommentSubmission submission,
  ) async {
    lastSubmission = submission;
    return DataCommandApplied(
      ThreadPostCommentReceipt(
        tid: submission.preparation.tid,
        pid: submission.preparation.pid,
      ),
    );
  }
}

final class FakeCommentToken implements ThreadPostCommentPreparationToken {
  const FakeCommentToken();
}

final ThreadReplyCapabilities threadReplyCapabilities = ThreadReplyCapabilities(
  values: DataCapabilitySet<ThreadReplyCapability>.supported(
    ThreadReplyCapability.values,
  ),
);

class FakeThreadReplyCommand implements ThreadReplyCommand {
  FakeThreadReplyCommand({
    this.result = const DataCommandApplied<ThreadReplyReceipt>(
      ThreadReplyReceipt(
        tid: '100',
        pid: 'p2',
        publicationState: ThreadPublicationState.published,
      ),
    ),
  });

  final DataCommandResult<ThreadReplyReceipt> result;
  final submissions = <ThreadReplySubmission>[];

  @override
  ThreadReplyCapabilities get capabilities => threadReplyCapabilities;

  @override
  Future<DataCommandResult<ThreadReplyReceipt>> execute(
    ThreadReplySubmission submission,
  ) async {
    submissions.add(submission);
    return result;
  }
}

class FakeAuthSessionController extends AuthSessionController {
  FakeAuthSessionController(this._session);

  final AuthSessionViewState _session;

  @override
  Future<AuthSessionViewState> build() async => _session;
}

class ReadingLifecycleObserver implements ThreadBodyReadingObserver {
  Completer<void>? flushGate;
  int flushCalls = 0;
  bool retired = false;
  @override
  bool tracks(String tid, String pid) => pid == '200';
  @override
  ThreadBodyRestoreTarget? restoreTarget({
    required String tid,
    required String pid,
    required Object bodyIdentity,
  }) => null;
  @override
  void onContentChanged(Object contentIdentity) {}
  @override
  void onViewport(ThreadBodyReadingViewport viewport) {}
  @override
  void onVisibility({required bool frontmost, required bool resumed}) {}
  @override
  void cancelPendingCompletion() {}
  @override
  Future<void> flush() {
    flushCalls++;
    return flushGate?.future ?? Future<void>.value();
  }

  @override
  void retire() {
    retired = true;
  }
}

typedef FakeThreadLoader = Future<ApiResult<ThreadDetailData>> Function(
  String tid,
  int page,
);

typedef FakeThreadQueryLoader = Future<ApiResult<ThreadDetailData>> Function(
  String tid,
  int page,
  Map<String, String> query,
);

class FakeThreadRepository implements ThreadRepository {
  FakeThreadRepository(FakeThreadLoader loader, {this.metadata})
    : _loader = ((tid, page, _) => loader(tid, page));

  FakeThreadRepository.withQuery(this._loader, {this.metadata});

  final FakeThreadQueryLoader _loader;
  final DataReadMetadata? metadata;
  final List<Map<String, String>> queryHistory = <Map<String, String>>[];

  @override
  ThreadDetailSourceCapabilities get capabilities =>
      ThreadDetailSourceCapabilities.full;

  @override
  Future<DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities>>
  getThreadDetail({
    required String tid,
    int page = 1,
    ThreadDetailQuery query = const ThreadDetailQuery(),
  }) async {
    final queryParameters = query.toRequestParameters();
    queryHistory.add(Map<String, String>.from(queryParameters));
    final result = await _loader(tid, page, queryParameters);
    final mapped = dataReadResultFromApiResult(
      result,
      capabilities: capabilities.toReadCapabilities(),
    );
    if (metadata != null &&
        mapped
            is DataReadSuccess<
              ThreadDetailData,
              ThreadDetailReadCapabilities
            >) {
      return DataReadSuccess(
        data: mapped.data,
        capabilities: mapped.capabilities,
        metadata: metadata!,
      );
    }
    return mapped;
  }
}

final class PageHandoff implements ThreadDetailHandoff {}

final class HandoffThreadRepository
    implements ThreadRepository, ThreadDetailHandoffReader {
  HandoffThreadRepository(this._handoff);

  final PageHandoff _handoff;
  int handoffReads = 0;
  int ordinaryReads = 0;

  @override
  ThreadDetailSourceCapabilities get capabilities =>
      ThreadDetailSourceCapabilities.full;

  @override
  Future<DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities>>
  getThreadDetail({
    required String tid,
    int page = 1,
    ThreadDetailQuery query = const ThreadDetailQuery(),
  }) async {
    ordinaryReads++;
    return _result(page);
  }

  @override
  Future<DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities>?>
  consumeHandoff(
    ThreadDetailHandoff handoff, {
    required String tid,
    required String pid,
    required int page,
    ThreadDetailQuery query = const ThreadDetailQuery(),
  }) async {
    handoffReads++;
    if (!identical(handoff, _handoff) ||
        tid != '100' ||
        pid != '200' ||
        page != 3 ||
        !query.isEmpty) {
      return null;
    }
    return _result(page);
  }

  DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities> _result(
    int page,
  ) => DataReadSuccess(
    data: threadNavigationTestData(page, pid: '200'),
    capabilities: capabilities.toReadCapabilities(),
    metadata: const DataReadMetadata.network(),
  );
}

class ThreadProjectionTestConverter implements TextConverter {
  ThreadProjectionTestConverter(this.mode);

  @override
  final TextConversionMode mode;
  int callCount = 0;

  @override
  String get id => 'thread-page-test:${mode.name}';

  @override
  Future<String> convertHtml(String html) async {
    callCount += 1;
    return html
        .replaceAll('软件', '軟體')
        .replaceAll('区', '區')
        .replaceAll('主题', '主題')
        .replaceAll('内容', '內容')
        .replaceAll('发型', '髮型')
        .replaceAll('用户', '用戶')
        .replaceAll('时间', '時間');
  }
}

class MemoryComposerDraftRepository implements ComposerDraftRepository {
  final Map<ComposerDraftIdentity, ComposerDraftSnapshot> _drafts =
      <ComposerDraftIdentity, ComposerDraftSnapshot>{};

  @override
  Future<void> deleteDraft(ComposerDraftIdentity identity) async {
    _drafts.remove(identity);
  }

  @override
  Future<ComposerDraftSnapshot?> loadDraft(
    ComposerDraftIdentity identity,
  ) async {
    return _drafts[identity];
  }

  @override
  Future<ComposerDraftPruneResult> pruneDrafts({
    Duration maxAge = const Duration(days: 30),
    int maxCount = 100,
  }) async {
    return ComposerDraftPruneResult(removedCount: 0, keptCount: _drafts.length);
  }

  @override
  Future<void> saveDraft(ComposerDraftSnapshot snapshot) async {
    _drafts[snapshot.identity] = snapshot;
  }

  @override
  Future<List<ComposerDraftSnapshot>> listDraftsForThread({
    required String fid,
    required String tid,
    String? title,
  }) async {
    return _drafts.values
        .where(
          (draft) => draft.identity.fid == fid && draft.identity.tid == tid,
        )
        .toList(growable: false);
  }
}

class NoopComposerImagePicker implements ComposerImagePicker {
  @override
  Future<List<ComposerPickedImage>> pickImagesInOrder() async {
    return const <ComposerPickedImage>[];
  }
}

class NoopComposerImageUploadCoordinator
    implements ComposerImageUploadCoordinator {
  @override
  void cancel() {}

  @override
  Stream<ComposerImageUploadEvent> uploadInOrder({
    required String fid,
    required List<ComposerImageAttachment> attachments,
  }) {
    return const Stream<ComposerImageUploadEvent>.empty();
  }
}

class FakeNovelRepository implements NovelRepository {
  final Set<String> _ids = <String>{};

  @override
  Future<String> createCategory({required String name}) async => 'default';

  @override
  Future<void> deleteCategory({required String categoryId}) async {}

  @override
  Future<List<NovelShelfCategory>> getCategories() async {
    return <NovelShelfCategory>[
      NovelShelfCategory(
        categoryId: 'default',
        name: '默认',
        sortOrder: 0,
        createdAt: DateTime(2026, 1, 1),
      ),
    ];
  }

  @override
  Future<NovelItem?> getDetail({required String novelId}) async {
    if (!_ids.contains(novelId)) {
      return null;
    }
    return NovelItem(
      novelId: novelId,
      sourceTid: '100',
      sourceFid: '49',
      sourceTypeId: null,
      sourceTagName: null,
      title: '测试小说',
      author: '作者A',
      coverImageUrl: null,
      updatedAt: DateTime(2026, 5, 3),
      episodeCount: 1,
    );
  }

  @override
  Future<NovelChapterContent?> getChapterContent({
    required String episodeId,
  }) async => null;

  @override
  Future<List<NovelEpisodeItem>> getEpisodes({
    required String novelId,
    bool descending = false,
  }) async {
    return const <NovelEpisodeItem>[];
  }

  @override
  Future<List<NovelItem>> getShelfItems({
    String categoryId = 'default',
  }) async => const <NovelItem>[];

  @override
  Future<void> moveNovelToCategory({
    required String novelId,
    required String fromCategoryId,
    required String toCategoryId,
  }) async {}

  @override
  Future<NovelReadingProgress?> getReadingProgress({
    required String novelId,
  }) async => null;

  @override
  Future<void> removeFromShelf({required String novelId}) async {
    _ids.remove(novelId);
  }

  @override
  Future<void> purgeWork({required String novelId}) async {
    _ids.remove(novelId);
  }

  @override
  Future<void> renameCategory({
    required String categoryId,
    required String newName,
  }) async {}

  @override
  Future<void> saveReadingProgress({
    required String novelId,
    required String episodeId,
    required double scrollOffset,
    NovelReaderFlowMode flowMode = NovelReaderFlowMode.vertical,
    int pageIndex = 0,
    int? pageCount,
    String? anchorNodeId,
    int anchorTextOffset = 0,
    int anchorFormatVersion = 0,
    String? anchorTextIdentity,
    bool? isProgressPercentValid,
    String? paginationKey,
    double progressPercent = 0,
  }) async {}

  @override
  Future<void> addReaderBookmark({
    required NovelReaderBookmark bookmark,
  }) async {}

  @override
  Future<List<NovelReaderBookmark>> listReaderBookmarks({
    required String novelId,
  }) async {
    return const <NovelReaderBookmark>[];
  }

  @override
  Future<void> removeReaderBookmark({required String bookmarkId}) async {}

  @override
  Future<void> toggleEpisodeBookmark({
    required String novelId,
    required String episodeId,
    required bool isBookmarked,
  }) async {}
}

// A built body can still be hidden while its first real layout is published.
Future<void> waitForThreadEntry(WidgetTester tester) => pumpThreadBodyUntil(
  tester,
  () => find.byType(ThreadDetailLoading).evaluate().isEmpty,
);
