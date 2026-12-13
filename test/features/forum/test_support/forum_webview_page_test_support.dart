import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/core/clipboard/clipboard_providers.dart';
import 'package:y300/core/clipboard/clipboard_text_writer.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/core/network/cookie_store.dart';
import 'package:y300/core/network/webview_cookie_sync_service.dart';
import 'package:y300/core/network/yamibo_forum_transport_providers.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/cache/domain/services/image_cache_service.dart';
import 'package:y300/features/favorites/data/providers/favorite_directory_providers.dart';
import 'package:y300/features/forum/data/services/forum_webview_redirect_resolver.dart';
import 'package:y300/features/composer_shared/domain/repositories/composer_draft_repository.dart';
import 'package:y300/features/composer_shared/data/providers/composer_providers.dart';
import 'package:y300/features/composer_shared/domain/models/composer_draft_models.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_controller.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_driver.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_external_launcher.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_page.dart';
import 'package:y300/features/history/data/providers/history_providers.dart';
import 'package:y300/features/history/domain/models/history_models.dart';
import 'package:y300/features/history/domain/services/history_visit_recorder.dart';
import 'package:y300/features/posting/data/providers/posting_providers.dart';
import 'package:y300/features/auth/application/verified_session_owner.dart';
import 'package:y300/features/profile/data/providers/thread_read_providers.dart';
import 'package:y300/features/profile/data/providers/friend_read_providers.dart';

import '../../profile/test_support/friend_read_fixture.dart';

import 'package:y300/features/reply/data/providers/reply_providers.dart';
import 'package:y300/features/tags/data/repositories/forum_tag_repository.dart';
import 'package:y300/features/tags/data/providers/tag_providers.dart';
import 'package:y300/features/tags/domain/forum_tag_lookup.dart';
import 'package:y300/features/tags/domain/forum_tag_models.dart';
import 'package:y300/features/thread/data/providers/thread_repository_providers.dart';
import 'package:y300/features/thread/data/services/thread_post_locator.dart';

import '../../../support/favorite_command_test_support.dart';

Matcher containsCssSelector(String selector) {
  final escapedSelector = RegExp.escape(selector);
  return contains(
    RegExp('(^|[^A-Za-z0-9_-])$escapedSelector(?=\$|[^A-Za-z0-9_-])'),
  );
}

Future<void> fwvPumpRouteWithoutSettlingEditor(
  WidgetTester tester, {
  Finder? readyWhen,
  bool requireEnabled = false,
}) async {
  // The composer intentionally keeps a caret animation alive. Waiting for
  // the route and its async controller to expose a real widget is sufficient;
  // pumpAndSettle would never converge while the editor caret is active.
  for (var attempt = 0; attempt < 20; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (readyWhen == null ||
        fwvIsVisibleAndReady(
          tester,
          readyWhen,
          requireEnabled: requireEnabled,
        )) {
      return;
    }
  }
  if (readyWhen != null) {
    expect(readyWhen, findsOneWidget);
  }
}

bool fwvIsVisibleAndReady(
  WidgetTester tester,
  Finder finder, {
  required bool requireEnabled,
}) {
  final elements = finder.evaluate().toList(growable: false);
  if (elements.isEmpty) {
    return false;
  }
  if (requireEnabled &&
      elements.every(
        (element) =>
            element.widget is IconButton &&
            (element.widget as IconButton).onPressed == null,
      )) {
    return false;
  }
  final rect = tester.getRect(finder);
  final renderViews = tester.binding.renderViews;
  if (renderViews.isEmpty) {
    return false;
  }
  final viewport = Offset.zero & renderViews.first.size;
  return rect.left >= viewport.left &&
      rect.top >= viewport.top &&
      rect.right <= viewport.right &&
      rect.bottom <= viewport.bottom;
}

Widget fwvBuildTestApp({
  required FWVFakeForumWebViewDriver driver,
  bool Function()? isAccountCurrent,
  CookieStore? cookieStore,
  ForumTagRepository? tagRepository,
  FWVFakeForumFavoriteRepository? favoriteRepository,
  ForumWebViewExternalLauncher? launcher,
  ClipboardTextWriter? clipboardWriter,
  FWVFakeThreadReplyAdapter? replyRepository,
  ComposerDraftRepository? replyDraftRepository,
  ThreadCreationPreparationRepository? postingFormMetadataRepository,
  ThreadCreationCommand? newThreadRepository,
  ForumWebViewNavigationPolicy navigationPolicy =
      ForumWebViewNavigationPolicy.keepWebView,
  WebViewCookieSyncService? cookieSyncService,
  ThreadRepository? threadRepository,
  ThreadPostLocator? threadPostLocator,
  ForumWebViewRedirectResolver? redirectResolver,
  HistoryVisitRecorder? historyRecorder,
  UserThreadDirectoryRepository? threadDirectory,
  ForumFriendFeedRepository? friendFeed,
  VerifiedSessionOwner? profileOwner = (uid: '101', revision: 0),
  ForumWebViewHostPurpose? hostPurpose,
}) {
  final resolvedFavoriteRepository =
      favoriteRepository ?? FWVFakeForumFavoriteRepository();
  return ProviderScope(
    overrides: [
      if (hostPurpose != null)
        forumWebViewHostPurposeProvider.overrideWithValue(hostPurpose),
      if (threadDirectory != null || friendFeed != null)
        verifiedSessionOwnerProvider.overrideWithValue(profileOwner),
      if (threadDirectory != null)
        userThreadDirectoryRepositoryProvider.overrideWithValue(
          threadDirectory,
        ),
      if (friendFeed != null) ...[
        friendFeedRepositoryProvider.overrideWithValue(friendFeed),
        friendRemovalCommandProvider.overrideWithValue(FriendRemovalFixture()),
      ],
      forumWebViewNavigationPolicyProvider.overrideWithValue(navigationPolicy),
      if (cookieSyncService != null)
        webViewCookieSyncServiceProvider.overrideWithValue(cookieSyncService),
      forumWebViewDriverProvider.overrideWith((ref) => driver),
      forumWebViewExternalLauncherProvider.overrideWithValue(
        launcher ?? FWVFakeForumWebViewExternalLauncher(),
      ),
      if (clipboardWriter != null)
        clipboardTextWriterProvider.overrideWithValue(clipboardWriter),
      cookieStoreProvider.overrideWithValue(
        cookieStore ?? FWVFakeCookieStore(),
      ),
      forumTagRepositoryProvider.overrideWithValue(
        tagRepository ?? FWVFakeForumTagRepository(),
      ),
      favoriteForumCommandProvider.overrideWithValue(
        resolvedFavoriteRepository,
      ),
      favoriteForumDirectoryRepositoryProvider.overrideWithValue(
        resolvedFavoriteRepository.directory,
      ),
      threadReplyPreparationProvider.overrideWithValue(
        replyRepository ?? FWVFakeThreadReplyAdapter(),
      ),
      threadReplyCommandProvider.overrideWithValue(
        replyRepository ?? FWVFakeThreadReplyAdapter(),
      ),
      composerDraftRepositoryProvider.overrideWithValue(
        replyDraftRepository ?? FWVMemoryComposerDraftRepository(),
      ),
      threadCreationPreparationProvider.overrideWithValue(
        postingFormMetadataRepository ??
            FWVFakeThreadCreationPreparationRepository(),
      ),
      threadCreationCommandProvider.overrideWithValue(
        newThreadRepository ?? FWVFakeThreadCreationCommand(),
      ),
      threadRepositoryProvider.overrideWithValue(
        threadRepository ?? FWVFakeThreadRepository(),
      ),
      threadPostLocatorProvider.overrideWithValue(
        threadPostLocator ?? FWVFakeThreadPostLocator(null),
      ),
      forumWebViewRedirectResolverProvider.overrideWithValue(
        redirectResolver ?? FWVFakeForumWebViewRedirectResolver(),
      ),
      imageCacheServiceProvider.overrideWithValue(FWVNoopImageCacheService()),
      historyVisitRecorderProvider.overrideWithValue(
        historyRecorder ?? FWVNoopHistoryVisitRecorder(),
      ),
    ],
    child: LocalizedTestApp(
      home: ForumWebViewPage(isAccountCurrent: isAccountCurrent),
    ),
  );
}

Widget fwvBuildRoutedTestApp({
  required FWVFakeForumWebViewDriver driver,
  CookieStore? cookieStore,
  ForumTagRepository? tagRepository,
  FWVFakeForumFavoriteRepository? favoriteRepository,
  ForumWebViewExternalLauncher? launcher,
  FWVFakeThreadReplyAdapter? replyRepository,
  ComposerDraftRepository? replyDraftRepository,
  ThreadCreationPreparationRepository? postingFormMetadataRepository,
  ThreadCreationCommand? newThreadRepository,
  ForumWebViewNavigationPolicy navigationPolicy =
      ForumWebViewNavigationPolicy.keepWebView,
  WebViewCookieSyncService? cookieSyncService,
  ThreadRepository? threadRepository,
  ThreadPostLocator? threadPostLocator,
  ForumWebViewRedirectResolver? redirectResolver,
  HistoryVisitRecorder? historyRecorder,
}) {
  final resolvedFavoriteRepository =
      favoriteRepository ?? FWVFakeForumFavoriteRepository();
  return ProviderScope(
    overrides: [
      forumWebViewNavigationPolicyProvider.overrideWithValue(navigationPolicy),
      if (cookieSyncService != null)
        webViewCookieSyncServiceProvider.overrideWithValue(cookieSyncService),
      forumWebViewDriverProvider.overrideWith((ref) => driver),
      forumWebViewExternalLauncherProvider.overrideWithValue(
        launcher ?? FWVFakeForumWebViewExternalLauncher(),
      ),
      cookieStoreProvider.overrideWithValue(
        cookieStore ?? FWVFakeCookieStore(),
      ),
      forumTagRepositoryProvider.overrideWithValue(
        tagRepository ?? FWVFakeForumTagRepository(),
      ),
      favoriteForumCommandProvider.overrideWithValue(
        resolvedFavoriteRepository,
      ),
      favoriteForumDirectoryRepositoryProvider.overrideWithValue(
        resolvedFavoriteRepository.directory,
      ),
      threadReplyPreparationProvider.overrideWithValue(
        replyRepository ?? FWVFakeThreadReplyAdapter(),
      ),
      threadReplyCommandProvider.overrideWithValue(
        replyRepository ?? FWVFakeThreadReplyAdapter(),
      ),
      composerDraftRepositoryProvider.overrideWithValue(
        replyDraftRepository ?? FWVMemoryComposerDraftRepository(),
      ),
      threadCreationPreparationProvider.overrideWithValue(
        postingFormMetadataRepository ??
            FWVFakeThreadCreationPreparationRepository(),
      ),
      threadCreationCommandProvider.overrideWithValue(
        newThreadRepository ?? FWVFakeThreadCreationCommand(),
      ),
      threadRepositoryProvider.overrideWithValue(
        threadRepository ?? FWVFakeThreadRepository(),
      ),
      threadPostLocatorProvider.overrideWithValue(
        threadPostLocator ?? FWVFakeThreadPostLocator(null),
      ),
      forumWebViewRedirectResolverProvider.overrideWithValue(
        redirectResolver ?? FWVFakeForumWebViewRedirectResolver(),
      ),
      imageCacheServiceProvider.overrideWithValue(FWVNoopImageCacheService()),
      historyVisitRecorderProvider.overrideWithValue(
        historyRecorder ?? FWVNoopHistoryVisitRecorder(),
      ),
    ],
    child: LocalizedTestApp(
      home: Builder(
        builder: (context) {
          return Scaffold(
            body: Center(
              child: FilledButton(
                key: const Key('open-forum-webview-page'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ForumWebViewPage(),
                    ),
                  );
                },
                child: const Text('打开论坛 WebView'),
              ),
            ),
          );
        },
      ),
    ),
  );
}

Object fwvThreadDocumentResult({
  required String title,
  String? forumName,
  String? canonicalHref,
  int postCount = 1,
}) {
  return jsonEncode(<String, Object?>{
    'title': title,
    'forumName': forumName,
    'canonicalHref': canonicalHref,
    'firstPostImageHref': '/data/attachment/forum/cover.jpg',
    'postCount': postCount,
  });
}

class FWVRecordingHistoryVisitRecorder implements HistoryVisitRecorder {
  final List<HistoryVisitDraft> drafts = <HistoryVisitDraft>[];

  @override
  Future<void> record(HistoryVisitDraft draft) async {
    drafts.add(draft);
  }
}

class FWVNoopHistoryVisitRecorder implements HistoryVisitRecorder {
  @override
  Future<void> record(HistoryVisitDraft draft) async {}
}

class FWVFakeForumWebViewDriver implements ForumWebViewDriver {
  final List<String> events = <String>[];
  final List<Uri> loadedUris = <Uri>[];
  final List<FWVLoadRequestRecord> loadRequests = <FWVLoadRequestRecord>[];
  final List<String> scripts = <String>[];
  final List<String> returningScripts = <String>[];
  final List<FWVSeededCookieRecord> seededCookies = <FWVSeededCookieRecord>[];
  String? title;
  bool holdTitleReads = false;
  final List<Completer<String?>> pendingTitleReads = <Completer<String?>>[];
  Object? javaScriptResult;
  bool canGoBackValue = false;
  int goBackCallCount = 0;
  int reloadCallCount = 0;
  int buildWidgetCallCount = 0;
  int probeCapabilitiesCallCount = 0;
  ForumWebViewBootstrapConfig? bootstrapConfig;
  ForumWebViewCapabilityProfile capabilityProfile =
      const ForumWebViewCapabilityProfile(
        documentStartMode: ForumWebViewDocumentStartMode.reliable,
        supportsContentBlockers: false,
        supportsTransparentBackground: true,
        supportsPlatformScrollTuning: true,
        supportsCookieHooks: true,
        supportsPageCommitVisible: true,
      );
  ForumWebViewCallbacks? _callbacks;

  @override
  Widget buildWidget({Key? key}) {
    buildWidgetCallCount += 1;
    return Container(key: key);
  }

  Future<void> dispatchPageStarted(String url) async {
    final callbacks = _callbacks;
    if (callbacks == null) {
      return;
    }
    callbacks.onPageStarted(url);
  }

  Future<void> dispatchPageFinished(String url) async {
    final callbacks = _callbacks;
    if (callbacks == null) {
      return;
    }
    await callbacks.onPageFinished(url);
  }

  Future<void> dispatchPageCommitVisible(String url) async {
    final onPageCommitVisible = _callbacks?.onPageCommitVisible;
    if (onPageCommitVisible == null) {
      return;
    }
    onPageCommitVisible(url);
  }

  Future<ForumWebViewNavigationDecision?> dispatchNavigationRequest(
    String url,
  ) async {
    final callbacks = _callbacks;
    if (callbacks == null) {
      return null;
    }
    return callbacks.onNavigationRequest(url);
  }

  @override
  Future<ForumWebViewCapabilityProfile> probeCapabilities() async {
    probeCapabilitiesCallCount += 1;
    events.add('probeCapabilities');
    return capabilityProfile;
  }

  @override
  Future<void> initialize({
    required ForumWebViewCallbacks callbacks,
    required ForumWebViewBootstrapConfig bootstrapConfig,
  }) async {
    events.add('initialize');
    this.bootstrapConfig = bootstrapConfig;
    _callbacks = callbacks;
  }

  @override
  Future<void> load(Uri uri, {Map<String, String> headers = const {}}) async {
    events.add('load');
    loadedUris.add(uri);
    loadRequests.add(
      FWVLoadRequestRecord(
        uri: uri,
        headers: Map<String, String>.from(headers),
      ),
    );
  }

  @override
  Future<void> reload() async {
    reloadCallCount += 1;
  }

  @override
  Future<bool> clearCookies() async {
    events.add('clearCookies');
    return true;
  }

  @override
  Future<String?> getTitle() async {
    if (holdTitleReads) {
      final completer = Completer<String?>();
      pendingTitleReads.add(completer);
      return completer.future;
    }
    return title;
  }

  @override
  Future<bool> canGoBack() async {
    return canGoBackValue;
  }

  @override
  Future<void> goBack() async {
    goBackCallCount += 1;
  }

  @override
  Future<void> runJavaScript(String script) async {
    scripts.add(script);
  }

  @override
  Future<Object?> runJavaScriptReturningResult(String script) async {
    returningScripts.add(script);
    return javaScriptResult;
  }

  @override
  Future<void> seedCookies({
    required String domain,
    required Map<String, String> cookies,
    String path = '/',
  }) async {
    events.add('seedCookies');
    seededCookies.add(
      FWVSeededCookieRecord(
        domain: domain,
        cookies: Map<String, String>.from(cookies),
        path: path,
      ),
    );
  }
}

class FWVFakeThreadRepository implements ThreadRepository {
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
    return DataReadSuccess<ThreadDetailData, ThreadDetailReadCapabilities>(
      data: ThreadDetailData(
        tid: tid,
        fid: '33',
        subject: '测试主题',
        author: 'alice',
        replies: 0,
        views: 1,
        currentPage: page,
        lastPage: page,
        perPage: 20,
        posts: [
          ThreadPost(
            pid: tid == '570388' ? '41575705' : 'p1',
            author: 'alice',
            authorId: '1',
            message: '<p>正文</p>',
            number: 1,
            isFirst: true,
            dateline: 'today',
          ),
        ],
      ),
      capabilities: capabilities.toReadCapabilities(),
      metadata: const DataReadMetadata.network(),
    );
  }
}

class FWVFakeThreadPostLocator implements ThreadPostLocator {
  FWVFakeThreadPostLocator(this.location, {this.pending});

  ThreadPostLocation? location;
  final Completer<ApiResult<ThreadPostLocation>>? pending;
  String? lastTid;
  String? lastPid;
  Uri? lastSourceUri;

  @override
  Future<ApiResult<ThreadPostLocation>> locate({
    required String tid,
    required String pid,
    required Uri sourceUri,
  }) async {
    lastTid = tid;
    lastPid = pid;
    lastSourceUri = sourceUri;
    if (pending != null) return pending!.future;
    final value = location;
    if (value == null) {
      return const ApiFailure<ThreadPostLocation>(
        ApiError(type: ApiErrorType.business, message: '测试未配置楼层定位'),
      );
    }
    return ApiSuccess<ThreadPostLocation>(value);
  }
}

class FWVFakeForumWebViewRedirectResolver
    implements ForumWebViewRedirectResolver {
  FWVFakeForumWebViewRedirectResolver({
    Uri? finalUri,
    ApiResult<ForumWebViewRedirectResolution>? result,
    this.pending,
  }) : result =
           result ??
           ApiSuccess<ForumWebViewRedirectResolution>(
             ForumWebViewRedirectResolution(
               finalUri:
                   finalUri ??
                   Uri.parse(
                     'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100',
                   ),
             ),
           );

  final ApiResult<ForumWebViewRedirectResolution> result;
  final Completer<ApiResult<ForumWebViewRedirectResolution>>? pending;
  int resolveCount = 0;
  Uri? lastSourceUri;

  @override
  Future<ApiResult<ForumWebViewRedirectResolution>> resolve(
    Uri sourceUri,
  ) async {
    lastSourceUri = sourceUri;
    resolveCount++;
    if (pending != null) return pending!.future;
    return result;
  }
}

class FWVNoopImageCacheService implements ImageCacheService {
  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) async {
    return CachedImageResult(
      success: false,
      cacheKey: request.cacheKey,
      fromCache: false,
    );
  }

  @override
  Future<CachedImageResult?> getCached(String cacheKey) async => null;

  @override
  Future<CachedImageResult> copyProtectedLocalFile(
    ImageCacheLocalCopyRequest request,
  ) async {
    return CachedImageResult.failed;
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
  Future<void> clearUnprotected() async {}

  @override
  Future<int> clearUnprotectedByRoles({
    required List<ImageCacheRole> roles,
  }) async {
    return 0;
  }
}

class FWVFakeForumWebViewExternalLauncher
    implements ForumWebViewExternalLauncher {
  final List<Uri> launchedUris = <Uri>[];

  @override
  Future<bool> launch(Uri uri) async {
    launchedUris.add(uri);
    return true;
  }
}

class FWVFakeClipboardTextWriter implements ClipboardTextWriter {
  FWVFakeClipboardTextWriter({this.error, this.pending});

  final Object? error;
  final Completer<void>? pending;
  final written = <String>[];

  @override
  Future<void> writeText(String text) async {
    written.add(text);
    await pending?.future;
    if (error != null) throw error!;
  }
}

class FWVMemoryComposerDraftRepository implements ComposerDraftRepository {
  final Map<String, ComposerDraftSnapshot> _drafts =
      <String, ComposerDraftSnapshot>{};

  @override
  Future<void> deleteDraft(ComposerDraftIdentity identity) async {
    _drafts.remove(identity.storageKey);
  }

  @override
  Future<List<ComposerDraftSnapshot>> listDraftsForThread({
    required String fid,
    required String tid,
  }) async {
    return _drafts.values
        .where(
          (draft) => draft.identity.fid == fid && draft.identity.tid == tid,
        )
        .toList(growable: false);
  }

  @override
  Future<ComposerDraftSnapshot?> loadDraft(
    ComposerDraftIdentity identity,
  ) async {
    return _drafts[identity.storageKey];
  }

  @override
  Future<ComposerDraftPruneResult> pruneDrafts({
    Duration maxAge = const Duration(days: 30),
    int maxCount = 100,
  }) async {
    return ComposerDraftPruneResult(removedCount: 0, keptCount: _drafts.length);
  }

  @override
  Future<void> saveDraft(ComposerDraftSnapshot draft) async {
    if (draft.isEmpty) {
      _drafts.remove(draft.identity.storageKey);
      return;
    }
    _drafts[draft.identity.storageKey] = draft;
  }
}

final class FWVTestThreadReplyToken implements ThreadReplyPreparationToken {
  const FWVTestThreadReplyToken();
}

final ThreadReplyCapabilities fwvThreadReplyCapabilities =
    ThreadReplyCapabilities(
      values: DataCapabilitySet<ThreadReplyCapability>.supported(
        ThreadReplyCapability.values,
      ),
    );

class FWVFakeThreadReplyAdapter
    implements ThreadReplyPreparationRepository, ThreadReplyCommand {
  FWVFakeThreadReplyAdapter({
    DataCommandResult<ThreadReplyReceipt>? result,
    DataReadResult<ThreadReplyPreparation, ThreadReplyCapabilities>?
    preparationResult,
  }) : result =
           result ??
           const DataCommandApplied<ThreadReplyReceipt>(
             ThreadReplyReceipt(
               tid: '123',
               pid: '41554318',
               publicationState: ThreadPublicationState.published,
             ),
           ),
       preparationResult =
           preparationResult ??
           DataReadSuccess<ThreadReplyPreparation, ThreadReplyCapabilities>(
             data: const ThreadReplyPreparation(
               target: ThreadReplyTarget.post(
                 fid: '55',
                 tid: '123',
                 pid: '41554317',
               ),
               quotePreview: '[quote]引用[/quote]',
               token: FWVTestThreadReplyToken(),
             ),
             capabilities: fwvThreadReplyCapabilities,
             metadata: const DataReadMetadata.network(),
           );

  final DataCommandResult<ThreadReplyReceipt> result;
  final DataReadResult<ThreadReplyPreparation, ThreadReplyCapabilities>
  preparationResult;
  final List<ThreadReplySubmission> sentDrafts = <ThreadReplySubmission>[];
  int prepareCallCount = 0;

  @override
  ThreadReplyCapabilities get capabilities => fwvThreadReplyCapabilities;

  @override
  Future<DataCommandResult<ThreadReplyReceipt>> execute(
    ThreadReplySubmission submission,
  ) async {
    sentDrafts.add(submission);
    return result;
  }

  @override
  Future<DataReadResult<ThreadReplyPreparation, ThreadReplyCapabilities>> load(
    ThreadReplyPreparationRequest request,
  ) async {
    prepareCallCount += 1;
    return preparationResult;
  }
}

class FWVSeededCookieRecord {
  const FWVSeededCookieRecord({
    required this.domain,
    required this.cookies,
    required this.path,
  });

  final String domain;
  final Map<String, String> cookies;
  final String path;
}

class FWVLoadRequestRecord {
  const FWVLoadRequestRecord({required this.uri, required this.headers});

  final Uri uri;
  final Map<String, String> headers;
}

class FWVPendingWebViewCookieJar implements WebViewCookieJar {
  final pending = Completer<Map<String, String>>();
  int readCount = 0;

  @override
  Future<Map<String, String>> readCookies(Uri uri) {
    readCount++;
    return pending.future;
  }

  @override
  Future<void> writeCookies(Uri uri, Map<String, String> cookies) async {}

  @override
  Future<void> clear() async {}
}

class FWVFakeCookieStore extends CookieStore {
  FWVFakeCookieStore({this.cookies = const <String, String>{}});

  final Map<String, String> cookies;

  @override
  Future<Map<String, String>> readCookieMap(Uri uri) async {
    return Map<String, String>.from(cookies);
  }

  @override
  Future<String?> readCookieHeader(Uri uri) async {
    return null;
  }
}

class FWVFakeForumTagRepository implements ForumTagRepository {
  @override
  Future<ForumTagLookup> loadLookup() async {
    return ForumTagLookup(const <ForumBoardTagSet>[
      ForumBoardTagSet(fid: '55', name: '综合区', tags: <ForumTagDefinition>[]),
    ]);
  }
}

typedef FWVFavoriteForumReadResult =
    DataReadResult<
      FavoriteForumDirectoryData,
      FavoriteForumDirectoryReadCapabilities
    >;

FavoriteForumEntry fwvFavoriteForum({
  required String fid,
  required String favid,
  required String title,
}) {
  return FavoriteForumEntry(
    fid: fid,
    title: title,
    remoteFavoriteId: favid,
    description: '',
    threadCount: 0,
    postCount: 0,
    todayPostCount: 0,
  );
}

class FWVFakeForumFavoriteRepository implements FavoriteForumCommand {
  FWVFakeForumFavoriteRepository({
    List<FavoriteForumEntry>? favoriteForums,
    List<FWVFavoriteForumReadResult>? loadResults,
    FavoriteForumDirectorySourceCapabilities? sourceCapabilities,
  }) : directory = FWVFakeFavoriteForumDirectoryRepository(
         favoriteForums ?? const <FavoriteForumEntry>[],
         loadResults ?? const <FWVFavoriteForumReadResult>[],
         sourceCapabilities ?? fwvFavoriteForumSourceCapabilities,
       );

  final FWVFakeFavoriteForumDirectoryRepository directory;

  final List<String> favoriteCalls = <String>[];
  final List<String> unfavoriteCalls = <String>[];

  int get loadCallCount => directory.loadCallCount;

  @override
  FavoriteMutationCapabilities get capabilities =>
      allFavoriteMutationCapabilities;

  @override
  Future<DataCommandResult<ForumFavoriteReceipt>> execute(
    SetForumFavoriteRequest request,
  ) async {
    if (request.targetState == FavoriteTargetState.favorited) {
      favoriteCalls.add(request.fid);
      directory.favoriteForums = <FavoriteForumEntry>[
        ...directory.favoriteForums.where((item) => item.fid != request.fid),
        fwvFavoriteForum(
          fid: request.fid,
          favid: 'fav-${request.fid}',
          title: '版块${request.fid}',
        ),
      ];
      return appliedForumFavorite(
        fid: request.fid,
        targetState: request.targetState,
        remoteFavoriteId: 'fav-${request.fid}',
      );
    }
    final favid = request.knownRemoteFavoriteId ?? '';
    unfavoriteCalls.add(favid);
    directory.favoriteForums = directory.favoriteForums
        .where(
          (item) => item.fid != request.fid && item.remoteFavoriteId != favid,
        )
        .toList();
    return appliedForumFavorite(
      fid: request.fid,
      targetState: request.targetState,
      remoteFavoriteId: favid,
    );
  }
}

class FWVFakeFavoriteForumDirectoryRepository
    implements FavoriteForumDirectoryRepository {
  FWVFakeFavoriteForumDirectoryRepository(
    List<FavoriteForumEntry> favoriteForums,
    List<FWVFavoriteForumReadResult> loadResults,
    this._capabilities,
  ) : favoriteForums = List<FavoriteForumEntry>.from(favoriteForums),
      _loadResults = List<FWVFavoriteForumReadResult>.from(loadResults);

  List<FavoriteForumEntry> favoriteForums;
  final List<FWVFavoriteForumReadResult> _loadResults;
  final FavoriteForumDirectorySourceCapabilities _capabilities;
  int loadCallCount = 0;

  @override
  FavoriteForumDirectorySourceCapabilities get capabilities => _capabilities;

  @override
  Future<FWVFavoriteForumReadResult> load(
    FavoriteForumDirectoryQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
  }) async {
    loadCallCount += 1;
    if (_loadResults.isNotEmpty) {
      final result = _loadResults.removeAt(0);
      if (result case DataReadSuccess<
        FavoriteForumDirectoryData,
        FavoriteForumDirectoryReadCapabilities
      >(
        :final data,
      )) {
        favoriteForums = List<FavoriteForumEntry>.from(data.items);
      }
      return result;
    }
    return DataReadSuccess(
      data: FavoriteForumDirectoryData(
        items: List<FavoriteForumEntry>.from(favoriteForums),
      ),
      capabilities: capabilities.toReadCapabilities(),
      metadata: const DataReadMetadata.network(),
    );
  }
}

final fwvFavoriteForumSourceCapabilities =
    FavoriteForumDirectorySourceCapabilities(
      values: DataCapabilitySet<FavoriteForumDirectoryCapability>.supported(
        FavoriteForumDirectoryCapability.values,
      ),
    );

final fwvUnsupportedRemoteIdentityCapabilities =
    FavoriteForumDirectorySourceCapabilities(
      values: DataCapabilitySet<FavoriteForumDirectoryCapability>.from(
        supported: FavoriteForumDirectoryCapability.values.where(
          (capability) =>
              capability !=
              FavoriteForumDirectoryCapability.stableRemoteFavoriteIdentity,
        ),
        unsupported: const <FavoriteForumDirectoryCapability>[
          FavoriteForumDirectoryCapability.stableRemoteFavoriteIdentity,
        ],
      ),
    );

final fwvFavoriteForumReadCapabilities = fwvFavoriteForumSourceCapabilities
    .toReadCapabilities();

final class FWVTestThreadCreationToken
    implements ThreadCreationPreparationToken {
  const FWVTestThreadCreationToken();
}

final ThreadCreationCapabilities fwvThreadCreationCapabilities =
    ThreadCreationCapabilities(
      values: DataCapabilitySet<ThreadCreationCapability>.supported(
        ThreadCreationCapability.values,
      ),
    );

class FWVFakeThreadCreationPreparationRepository
    implements ThreadCreationPreparationRepository {
  FWVFakeThreadCreationPreparationRepository({this.metadata});

  final ThreadCreationPreparation? metadata;
  int callCount = 0;

  @override
  ThreadCreationCapabilities get capabilities => fwvThreadCreationCapabilities;

  @override
  Future<DataReadResult<ThreadCreationPreparation, ThreadCreationCapabilities>>
  load(ThreadCreationPreparationRequest request) async {
    callCount += 1;
    final value =
        metadata ??
        ThreadCreationPreparation(
          fid: request.fid,
          forumName: '集成测试版块',
          threadTypes: const <ThreadCreationType>[],
          threadSorts: const <ThreadCreationSort>[],
          typeRequired: false,
          sortRequired: false,
          maxSubjectLength: 0,
          maxMessageLength: 0,
          token: const FWVTestThreadCreationToken(),
        );
    return DataReadSuccess<
      ThreadCreationPreparation,
      ThreadCreationCapabilities
    >(
      data: value,
      capabilities: fwvThreadCreationCapabilities,
      metadata: const DataReadMetadata.network(),
    );
  }
}

class FWVFakeThreadCreationCommand implements ThreadCreationCommand {
  FWVFakeThreadCreationCommand({
    DataCommandResult<ThreadCreationReceipt>? result,
  }) : _result =
           result ??
           const DataCommandApplied<ThreadCreationReceipt>(
             ThreadCreationReceipt(
               tid: '900001',
               pid: '910001',
               publicationState: ThreadPublicationState.published,
               readAccess: ThreadReadAccessEvidence(
                 kind: ThreadReadAccessEvidenceKind.unrestricted,
                 requested: 0,
                 actual: 0,
               ),
             ),
           );

  final DataCommandResult<ThreadCreationReceipt> _result;
  final List<ThreadCreationSubmission> submittedPayloads =
      <ThreadCreationSubmission>[];

  @override
  ThreadCreationCapabilities get capabilities => fwvThreadCreationCapabilities;

  @override
  Future<DataCommandResult<ThreadCreationReceipt>> execute(
    ThreadCreationSubmission submission,
  ) async {
    submittedPayloads.add(submission);
    return _result;
  }
}

class FWVMemoryWebViewCookieJar implements WebViewCookieJar {
  final cookies = <String, String>{};
  int clearCount = 0;
  @override
  Future<Map<String, String>> readCookies(Uri uri) async => Map.of(cookies);
  @override
  Future<void> writeCookies(Uri uri, Map<String, String> values) async =>
      cookies.addAll(values);
  @override
  Future<void> clear() async {
    clearCount++;
    cookies.clear();
  }
}
