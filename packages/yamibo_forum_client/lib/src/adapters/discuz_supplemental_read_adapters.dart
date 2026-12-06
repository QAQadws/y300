// ignore_for_file: public_member_api_docs

import 'dart:convert';

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../client/forum_client_config.dart';
import '../contracts/cache_load_policy.dart';
import '../contracts/data_read_contract.dart';
import '../contracts/message_directories.dart';
import '../contracts/sticker_catalog.dart';
import '../contracts/thread_supplemental_reads.dart';
import '../contracts/thread_detail_models.dart';
import '../network/forum_network.dart';
import '../network/forum_request.dart';
import '../network/forum_request_profile.dart';
import '../network/forum_response.dart';
import '../parsing/discuz_html_document.dart';
import '../network/forum_transport.dart';
import '../parsing/loose_json.dart';
import '../parsing/discuz_message_attention_identity.dart';
import 'discuz_api_client.dart';
import 'discuz_ucenter_avatar_resolver.dart';
import 'thread_detail_api_mapper.dart';
import 'thread_detail_html_parser.dart';
import 'thread_detail_handoff_coordinator.dart';

final class DiscuzForumNotificationRepository
    implements ForumNotificationRepository {
  const DiscuzForumNotificationRepository(this._api);
  final DiscuzApiClient _api;

  @override
  ForumNotificationSourceCapabilities get capabilities =>
      _notificationCapabilities;

  @override
  Future<
    DataReadResult<ForumNotificationPage, ForumNotificationReadCapabilities>
  >
  load(
    ForumNotificationQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
  }) async {
    if (query.page < 1) return _businessFailure('notification_page_invalid');
    if (query.expectedUserId != null &&
        discuzMessageAttentionIdentity(query.expectedUserId) == null) {
      return _businessFailure('notification_viewer_invalid');
    }
    if (query.cancellation?.isCancelled ?? false) {
      return _messageReadCancelled();
    }
    final response = await _api.get(
      module: 'mynotelist',
      queryParameters: {'version': '3', 'page': query.page},
      cancellation: query.cancellation,
      expectedUserId: query.expectedUserId,
    );
    if (query.cancellation?.isCancelled ?? false) {
      return _messageReadCancelled();
    }
    if (response case ForumTransportError<ForumResponse<DiscuzApiEnvelope>>(
      :final failure,
    )) {
      return _messageReadFailure(failure);
    }
    try {
      final verifiedResponse =
          (response as ForumTransportSuccess<ForumResponse<DiscuzApiEnvelope>>)
              .response;
      final variables = verifiedResponse.body.variables;
      if (!_messageViewerMatches(variables, query.expectedUserId)) {
        return _messageViewerFailure();
      }
      final avatars = _messageAvatars(_api.config, variables);
      final items = _messageRows(
        variables['list'],
      ).map((item) => _notification(item, avatars)).toList(growable: false);
      _unique(items.map((item) => item.id), 'notification_identity_invalid');
      final page = _messagePage(variables, items.length, query.page);
      return DataReadSuccess(
        data: ForumNotificationPage(
          items: List.unmodifiable(items),
          count: page.$1,
          page: page.$2,
          perPage: page.$3,
        ),
        capabilities: capabilities.toReadCapabilities(),
        metadata: const DataReadMetadata.network(),
      );
    } on FormatException catch (error) {
      return _parseFailure('notification_parse_failed', error);
    }
  }

  ForumNotificationItem _notification(
    Map<String, Object?> item,
    DiscuzUCenterAvatarResolver avatars,
  ) {
    final id = LooseJson.string(item['id']).trim();
    if (id.isEmpty) throw const FormatException('notification_id_missing');
    final rawDateline = LooseJson.string(item['dateline']).trim();
    final seconds = int.tryParse(rawDateline);
    return ForumNotificationItem(
      id: id,
      type: LooseJson.string(item['type']).trim(),
      isNew: LooseJson.boolean(item['new']),
      authorId: LooseJson.string(item['authorid']).trim(),
      authorName: LooseJson.string(item['author']).trim(),
      authorAvatarUrl: avatars.resolve(LooseJson.string(item['authorid'])),
      noteMarkup: LooseJson.string(item['note']),
      // space_notice has already subtracted the visible notification from
      // from_num. Preserve that additional count without subtracting again.
      duplicateCount: LooseJson.integer(item['from_num']).clamp(0, 0x7fffffff),
      occurredAt: seconds != null && seconds > 0
          ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)
          : null,
      rawDateline: rawDateline,
    );
  }
}

final class DiscuzForumPrivateMessageRepository
    implements ForumPrivateMessageRepository {
  const DiscuzForumPrivateMessageRepository(this._api);
  final DiscuzApiClient _api;

  @override
  ForumPrivateMessageSourceCapabilities get capabilities =>
      _messageCapabilities;

  @override
  Future<
    DataReadResult<ForumPrivateMessagePage, ForumPrivateMessageReadCapabilities>
  >
  load(
    ForumPrivateMessageQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
  }) async {
    final target = query.target;
    if (query.page < (target == null ? 1 : 0) ||
        (target != null && !_positive(target.id))) {
      return _businessFailure('private_message_query_invalid');
    }
    if (query.expectedUserId != null &&
        discuzMessageAttentionIdentity(query.expectedUserId) == null) {
      return _businessFailure('private_message_viewer_invalid');
    }
    if (query.cancellation?.isCancelled ?? false) {
      return _messageReadCancelled();
    }
    // v4 drops group type, participant count and exact timestamps. v1 exposes
    // the same space_pm.php data used by the mobile page without those losses.
    final parameters = <String, Object?>{
      'version': '1',
      if (query.page > 0) 'page': query.page,
      if (target == null) 'filter': 'privatepm',
      if (target != null) ...{
        'subop': 'view',
        if (target.kind == ForumConversationKind.direct)
          'touid': target.id
        else ...{
          'plid': target.id,
          'type': '1',
        },
      },
    };
    final response = await _api.get(
      module: 'mypm',
      queryParameters: parameters,
      cancellation: query.cancellation,
      expectedUserId: query.expectedUserId,
    );
    if (query.cancellation?.isCancelled ?? false) {
      return _messageReadCancelled();
    }
    if (response case ForumTransportError<ForumResponse<DiscuzApiEnvelope>>(
      :final failure,
    )) {
      return _messageReadFailure(failure);
    }
    try {
      final verifiedResponse =
          (response as ForumTransportSuccess<ForumResponse<DiscuzApiEnvelope>>)
              .response;
      final variables = verifiedResponse.body.variables;
      if (!_messageViewerMatches(variables, query.expectedUserId)) {
        return _messageViewerFailure();
      }
      final avatars = _messageAvatars(_api.config, variables);
      final items = _messageRows(
        variables['list'],
      ).map((item) => _message(item, avatars)).toList(growable: false);
      _unique(
        items.map((item) => item.messageId),
        'private_message_identity_invalid',
      );
      final page = _messagePage(variables, items.length, query.page);
      return DataReadSuccess(
        data: ForumPrivateMessagePage(
          items: List.unmodifiable(items),
          count: page.$1,
          page: page.$2,
          perPage: page.$3,
          currentUserId: LooseJson.string(variables['member_uid']).trim(),
          replyMessageId: LooseJson.string(variables['pmid']).trim(),
        ),
        capabilities: capabilities.toReadCapabilities(),
        metadata: const DataReadMetadata.network(),
      );
    } on FormatException catch (error) {
      return _parseFailure('private_message_parse_failed', error);
    }
  }

  ForumPrivateMessageItem _message(
    Map<String, Object?> item,
    DiscuzUCenterAvatarResolver avatars,
  ) {
    final id = LooseJson.string(item['pmid']).trim();
    if (id.isEmpty) throw const FormatException('private_message_id_missing');
    final conversation = LooseJson.string(item['plid']).trim();
    final fromUserId = _firstMessageValue(item, [
      'msgfromid',
      'lastauthorid',
      'authorid',
    ]);
    final toUserId = LooseJson.string(item['touid']).trim();
    final rawDateline = _firstMessageValue(item, [
      'dateline',
      'lastdateline',
      'vdateline',
    ]);
    return ForumPrivateMessageItem(
      messageId: id,
      conversationId: conversation.isEmpty ? null : conversation,
      isNew: LooseJson.boolean(item['isnew']),
      subject: LooseJson.string(item['subject']),
      fromUserId: fromUserId,
      fromUserAvatarUrl: avatars.resolve(fromUserId),
      fromUserName: _firstMessageValue(item, [
        'msgfrom',
        'lastauthor',
        'author',
      ]),
      toUserId: toUserId,
      toUserAvatarUrl: avatars.resolve(toUserId),
      toUserName: LooseJson.string(item['tousername']).trim(),
      message: LooseJson.string(item['message']),
      sentAt: _parseDiscuzDateTime(rawDateline),
      rawDateline: rawDateline,
      isGroupConversation: LooseJson.integer(item['pmtype']) == 2,
      participantCount: LooseJson.integer(item['members']),
    );
  }
}

DiscuzUCenterAvatarResolver _messageAvatars(
  ForumClientConfig config,
  Map<String, Object?> variables,
) => DiscuzUCenterAvatarResolver(
  siteOrigin: config.siteOrigin,
  currentUserId: LooseJson.string(variables['member_uid']),
  currentUserAvatar: LooseJson.string(variables['member_avatar']),
);

// Message reads are intentionally uncached: the source marks rows as read and
// their contents must never survive an account change in a shared disk cache.
bool _messageViewerMatches(
  Map<String, Object?> variables,
  String? expectedUserId,
) =>
    expectedUserId == null ||
    discuzMessageAttentionIdentity(variables['member_uid']) == expectedUserId;

DataReadFailure<T, C> _messageViewerFailure<T, C>() => const DataReadFailure(
  kind: DataReadFailureKind.unauthorized,
  code: 'message_viewer_mismatch',
  diagnosticMessage: 'message_viewer_mismatch',
);

DataReadFailure<T, C> _messageReadCancelled<T, C>() => const DataReadFailure(
  kind: DataReadFailureKind.cancelled,
  code: 'request_cancelled',
  diagnosticMessage: 'request_cancelled',
);

DataReadFailure<T, C> _messageReadFailure<T, C>(ForumTransportFailure failure) {
  final code = failure.code.split('//').first;
  if (code == 'login_before_enter_home' || code == 'to_login') {
    return const DataReadFailure(
      kind: DataReadFailureKind.unauthorized,
      code: 'message_login_required',
      diagnosticMessage: 'message_login_required',
    );
  }
  return _failure(failure);
}

Iterable<Map<String, Object?>> _messageRows(Object? source) sync* {
  final Iterable<Object?> rows;
  if (source is List) {
    rows = source;
  } else if (source is Map &&
      source.keys.every((key) => RegExp(r'^\d+$').hasMatch(key.toString()))) {
    rows = source.values;
  } else {
    throw const FormatException('message_list_invalid');
  }
  for (final row in rows) {
    if (row is! Map || row.isEmpty) {
      throw const FormatException('message_row_invalid');
    }
    yield LooseJson.map(row);
  }
}

(int, int, int) _messagePage(
  Map<String, Object?> variables,
  int itemCount,
  int requestedPage,
) {
  final count = LooseJson.integer(variables['count'], fallback: -1);
  final rawPage = LooseJson.integer(variables['page'], fallback: -1);
  final perPage = LooseJson.integer(variables['perpage'], fallback: -1);
  // Discuz returns ceil(0 / perpage) == 0 for a new, empty conversation.
  final page = rawPage == 0 && count == 0 && requestedPage == 0 ? 1 : rawPage;
  if (count < itemCount ||
      perPage < 1 ||
      page < 1 ||
      (requestedPage > 0 && page != requestedPage)) {
    throw const FormatException('message_pagination_invalid');
  }
  return (count, page, perPage);
}

String _firstMessageValue(Map<String, Object?> item, List<String> keys) {
  for (final key in keys) {
    final value = LooseJson.string(item[key]).trim();
    if (value.isNotEmpty && value != '0') return value;
  }
  return '';
}

DateTime? _parseDiscuzDateTime(String source) {
  final value = source.trim();
  final seconds = int.tryParse(value);
  if (seconds != null && seconds > 0) {
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  }
  final match = RegExp(
    r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:\s+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  ).firstMatch(value);
  if (match == null) return null;
  return DateTime(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
    int.tryParse(match.group(4) ?? '') ?? 0,
    int.tryParse(match.group(5) ?? '') ?? 0,
    int.tryParse(match.group(6) ?? '') ?? 0,
  );
}

final class DiscuzForumStickerCatalogRepository
    implements ForumStickerCatalogRepository {
  DiscuzForumStickerCatalogRepository({
    required this.api,
    required this.config,
    this.store,
    this.freshFor = const Duration(days: 7),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final DiscuzApiClient api;
  final ForumClientConfig config;
  final ForumStickerCatalogStore? store;
  final Duration freshFor;
  final DateTime Function() _now;

  @override
  ForumStickerCatalogSourceCapabilities get capabilities =>
      _stickerCapabilities;

  @override
  Future<
    DataReadResult<ForumStickerCatalogData, ForumStickerCatalogReadCapabilities>
  >
  load(
    ForumStickerCatalogQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
  }) async {
    final cached = await _cached();
    if (!query.forceRefresh &&
        cachePolicy == CacheLoadPolicy.cacheFirst &&
        cached != null &&
        _now().difference(cached.$2) <= freshFor) {
      return _success(cached.$1, refreshed: false, fresh: true);
    }
    final response = await api.get(
      module: 'smiley',
      queryParameters: const {'version': '4'},
    );
    if (response case ForumTransportError<ForumResponse<DiscuzApiEnvelope>>(
      :final failure,
    )) {
      if (cached != null) {
        return _success(cached.$1, refreshed: false, fresh: false);
      }
      return _failure(failure);
    }
    try {
      final variables =
          (response as ForumTransportSuccess<ForumResponse<DiscuzApiEnvelope>>)
              .response
              .body
              .variables;
      final data = _mapStickers(variables, refreshed: true);
      await _write(variables);
      return DataReadSuccess(
        data: data,
        capabilities: capabilities.toReadCapabilities(),
        metadata: const DataReadMetadata.network(),
      );
    } on FormatException catch (error) {
      if (cached != null) {
        return _success(cached.$1, refreshed: false, fresh: false);
      }
      return _parseFailure('sticker_catalog_parse_failed', error);
    }
  }

  Future<(Map<String, Object?>, DateTime)?> _cached() async {
    try {
      final encoded = await store?.read();
      if (encoded == null || encoded.trim().isEmpty) return null;
      final root = LooseJson.map(jsonDecode(encoded));
      final raw = LooseJson.map(root['raw']);
      final variables = raw.containsKey('Variables')
          ? LooseJson.map(raw['Variables'])
          : LooseJson.map(root['variables']);
      if (variables.isEmpty) return null;
      final timestamp = LooseJson.integer(root['fetchedAt']);
      return (
        variables,
        timestamp > 0
            ? DateTime.fromMillisecondsSinceEpoch(timestamp)
            : DateTime.fromMillisecondsSinceEpoch(0),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(Map<String, Object?> variables) async {
    try {
      await store?.write(
        jsonEncode(<String, Object?>{
          'raw': <String, Object?>{'Variables': variables},
          'fetchedAt': _now().millisecondsSinceEpoch,
          'module': 'smiley',
          'version': '4',
        }),
      );
    } catch (_) {}
  }

  DataReadResult<ForumStickerCatalogData, ForumStickerCatalogReadCapabilities>
  _success(
    Map<String, Object?> variables, {
    required bool refreshed,
    required bool fresh,
  }) {
    try {
      return DataReadSuccess(
        data: _mapStickers(variables, refreshed: refreshed),
        capabilities: capabilities.toReadCapabilities(),
        metadata: DataReadMetadata(
          origin: DataReadOrigin.freshSnapshot,
          freshness: fresh
              ? DataReadFreshness.freshCache
              : DataReadFreshness.staleOrUnknown,
        ),
      );
    } on FormatException catch (error) {
      return _parseFailure('sticker_catalog_parse_failed', error);
    }
  }

  ForumStickerCatalogData _mapStickers(
    Map<String, Object?> variables, {
    required bool refreshed,
  }) {
    final groups = <ForumStickerGroup>[];
    final groupIds = <String>{};
    for (final rawGroup in LooseJson.list(variables['smilies'])) {
      final items = <ForumStickerItem>[];
      for (final rawItem in LooseJson.list(rawGroup)) {
        final map = LooseJson.map(rawItem);
        final rawCode = LooseJson.string(map['code']).trim();
        final rawImage = LooseJson.string(map['image']).trim();
        if (rawCode.isEmpty || rawImage.isEmpty) continue;
        final path = _normalizeImagePath(rawImage);
        if (path.isEmpty) continue;
        items.add(
          ForumStickerItem(
            rawCodePattern: rawCode,
            insertionCode: _normalizeCode(rawCode),
            imagePath: path,
            imageUri: config.siteOrigin.replace(
              path: '/static/image/smiley/$path',
            ),
          ),
        );
      }
      if (items.isEmpty) continue;
      final id = items.first.imagePath.split('/').first;
      if (id.isEmpty || !groupIds.add(id)) {
        throw const FormatException('sticker_group_identity_invalid');
      }
      groups.add(ForumStickerGroup(id: id, items: List.unmodifiable(items)));
    }
    return ForumStickerCatalogData(
      groups: List.unmodifiable(groups),
      refreshed: refreshed,
    );
  }

  String _normalizeImagePath(String source) {
    var path = Uri.tryParse(source)?.path ?? source;
    const marker = '/static/image/smiley/';
    final markerIndex = path.indexOf(marker);
    if (markerIndex >= 0) path = path.substring(markerIndex + marker.length);
    return path.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '').trim();
  }

  String _normalizeCode(String raw) {
    var value = raw.trim();
    if (value.length >= 2 && value.startsWith('/') && value.endsWith('/')) {
      value = value.substring(1, value.length - 1);
    }
    return value
        .replaceAll(r'\{', '{')
        .replaceAll(r'\}', '}')
        .replaceAll(r'\:', ':');
  }
}

final class DiscuzThreadPostCommentsRepository
    implements ThreadPostCommentsRepository {
  DiscuzThreadPostCommentsRepository({
    required this.config,
    required this.network,
    required this.requestProfiles,
  }) : _commentParser = ThreadDetailHtmlParser(siteOrigin: config.siteOrigin);

  final ForumClientConfig config;
  final ForumClientNetwork network;
  final ForumRequestProfileResolver requestProfiles;
  final ThreadDetailHtmlParser _commentParser;

  @override
  ThreadPostCommentsSourceCapabilities get capabilities =>
      _commentsCapabilities;

  @override
  Future<
    DataReadResult<ThreadPostCommentsPage, ThreadPostCommentsReadCapabilities>
  >
  load(
    ThreadPostCommentsQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.networkFirst,
  }) async {
    if (!_positive(query.tid) || !_positive(query.pid) || query.page < 2) {
      return _businessFailure('thread_post_comments_query_invalid');
    }
    final uri = config.siteOrigin.replace(
      path: '/forum.php',
      queryParameters: {
        'mod': 'misc',
        'action': 'commentmore',
        'tid': query.tid,
        'pid': query.pid,
        'page': '${query.page}',
        'mobile': '2',
        'inajax': '1',
      },
    );
    final referer = config.siteOrigin.replace(
      path: '/forum.php',
      queryParameters: {'mod': 'viewthread', 'tid': query.tid, 'mobile': '2'},
    );
    final result = await network.send(
      ForumRequest(
        method: ForumRequestMethod.get,
        uri: uri,
        context: const ForumRequestContext(
          operation: 'thread.post.comments',
          pageKind: 'thread.detail',
        ),
        headers: requestProfiles
            .resolve(ForumRequestProfileKind.mobileHtml, referer: referer)
            .headers,
      ),
    );
    if (result case ForumTransportError<ForumResponse<Object?>>(
      :final failure,
    )) {
      return _failure(failure);
    }
    final response =
        (result as ForumTransportSuccess<ForumResponse<Object?>>).response;
    if (response.uri.scheme != config.siteOrigin.scheme ||
        response.uri.host != config.siteOrigin.host ||
        response.uri.port != config.siteOrigin.port) {
      return _parseFailure(
        'thread_post_comments_cross_site',
        const FormatException('comment response left site'),
      );
    }
    if (response.statusCode == 401) {
      return const DataReadFailure(
        kind: DataReadFailureKind.unauthorized,
        code: 'thread_post_comments_login_required',
        diagnosticMessage: 'thread_post_comments_login_required',
      );
    }
    if (response.statusCode == 403) {
      return _businessFailure('thread_post_comments_permission_denied');
    }
    if (response.statusCode != null && response.statusCode! >= 500) {
      return DataReadFailure(
        kind: DataReadFailureKind.server,
        code: 'thread_post_comments_server_failed',
        statusCode: response.statusCode,
        diagnosticMessage: 'thread_post_comments_server_failed',
      );
    }
    if (response.statusCode != 200 ||
        response.uri.path != '/forum.php' ||
        response.uri.queryParameters['mod'] != 'misc' ||
        response.uri.queryParameters['action'] != 'commentmore' ||
        response.uri.queryParameters['tid'] != query.tid ||
        response.uri.queryParameters['pid'] != query.pid ||
        response.uri.queryParameters['page'] != '${query.page}') {
      return _parseFailure(
        'thread_post_comments_response_unconfirmed',
        const FormatException('comment response identity unconfirmed'),
      );
    }
    try {
      if (response.body is! String) {
        throw const FormatException('comment response is not text');
      }
      final xml = RegExp(
        r'<root(?:\s[^>]*)?>[\s\S]*?<!\[CDATA\[([\s\S]*?)\]\]>[\s\S]*?</root\s*>',
        caseSensitive: false,
      ).firstMatch(response.body as String);
      if (xml == null) {
        throw const FormatException('comment AJAX payload missing');
      }
      final document = html_parser.parse(xml.group(1)!);
      if (document.querySelector('form[action*="mod=logging"]') != null) {
        return const DataReadFailure(
          kind: DataReadFailureKind.unauthorized,
          code: 'thread_post_comments_login_required',
          diagnosticMessage: 'thread_post_comments_login_required',
        );
      }
      if (document.querySelector('.alert_error, .showmessage, #messagetext') !=
          null) {
        return _businessFailure('thread_post_comments_permission_denied');
      }
      final rows = document.querySelectorAll('.plc[id^="commentdetail_"]');
      final current = int.tryParse(
        document.querySelector('.pg strong')?.text.trim() ?? '',
      );
      if (rows.isEmpty || current != query.page) {
        throw const FormatException('comment page or mobile rows missing');
      }
      final comments = _commentParser.parseMobileCommentRows(document.body!);
      if (comments.isEmpty) {
        throw const FormatException('comment rows contained no readable items');
      }
      int? next;
      for (final link in document.querySelectorAll('.pg a.nxt')) {
        final href = link.attributes['href'];
        final parsed = _sameSiteUrl(href);
        if (parsed == null) {
          throw const FormatException('comment next link left site');
        }
        final params = Uri.parse(parsed).queryParameters;
        if (params['mod'] != 'misc' ||
            params['action'] != 'commentmore' ||
            params['tid'] != query.tid ||
            params['pid'] != query.pid) {
          throw const FormatException('comment next link identity invalid');
        }
        final candidate = int.tryParse(params['page'] ?? '');
        if (candidate != query.page + 1) {
          throw const FormatException('comment continuation did not advance');
        }
        next = candidate;
      }
      return DataReadSuccess(
        data: ThreadPostCommentsPage(
          tid: query.tid,
          pid: query.pid,
          page: query.page,
          comments: List.unmodifiable(comments),
          nextPage: next,
        ),
        capabilities: ThreadPostCommentsReadCapabilities(
          values: capabilities.values.withSupport(
            ThreadPostCommentsCapability.commentIdentity,
            comments.every((comment) => comment.commentId != null)
                ? DataCapabilitySupport.supported
                : DataCapabilitySupport.unknown,
          ),
        ),
        metadata: const DataReadMetadata.network(),
      );
    } on FormatException catch (error) {
      return _parseFailure('thread_post_comments_parse_failed', error);
    }
  }

  String? _sameSiteUrl(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final uri = config.siteOrigin.resolve(raw.replaceAll('&amp;', '&'));
    if (uri.scheme != config.siteOrigin.scheme ||
        uri.host != config.siteOrigin.host ||
        uri.port != config.siteOrigin.port) {
      return null;
    }
    return uri.toString();
  }
}

final class DiscuzThreadPostRatingsRepository
    implements ThreadPostRatingsRepository {
  DiscuzThreadPostRatingsRepository({
    required this.config,
    required this.network,
    required this.requestProfiles,
  });

  final ForumClientConfig config;
  final ForumClientNetwork network;
  final ForumRequestProfileResolver requestProfiles;

  @override
  ThreadPostRatingsSourceCapabilities get capabilities => _ratingsCapabilities;

  @override
  Future<
    DataReadResult<ThreadPostRatingsData, ThreadPostRatingsReadCapabilities>
  >
  load(
    ThreadPostRatingsQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.networkFirst,
  }) async {
    if (!_positive(query.tid) || !_positive(query.pid)) {
      return _businessFailure('thread_post_ratings_query_invalid');
    }
    final uri = config.siteOrigin.replace(
      path: '/forum.php',
      queryParameters: {
        'mod': 'misc',
        'action': 'viewratings',
        'tid': query.tid,
        'pid': query.pid,
        'infloat': 'yes',
        'handlekey': 'viewratings',
        'inajax': '1',
        'ajaxtarget': 'fwin_content_viewratings',
      },
    );
    final referer = config.siteOrigin.replace(
      path: '/forum.php',
      queryParameters: {'mod': 'viewthread', 'tid': query.tid, 'mobile': '2'},
    );
    final response = await network.send(
      ForumRequest(
        method: ForumRequestMethod.get,
        uri: uri,
        context: const ForumRequestContext(
          operation: 'thread.post.ratings',
          pageKind: 'thread.detail',
        ),
        headers: requestProfiles
            .resolve(ForumRequestProfileKind.desktopHtml, referer: referer)
            .headers,
      ),
    );
    if (response case ForumTransportError<ForumResponse<Object?>>(
      :final failure,
    )) {
      return _failure(failure);
    }
    try {
      final body = (response as ForumTransportSuccess<ForumResponse<Object?>>)
          .response
          .body;
      if (body is! String) throw const FormatException('ratings_text_expected');
      return DataReadSuccess(
        data: _parseRatings(body),
        capabilities: capabilities.toReadCapabilities(),
        metadata: const DataReadMetadata.network(),
      );
    } on FormatException catch (error) {
      return _parseFailure('thread_post_ratings_parse_failed', error);
    }
  }

  ThreadPostRatingsData _parseRatings(String source) {
    final match = RegExp(
      r'<root(?:\s[^>]*)?>[\s\S]*?<!\[CDATA\[([\s\S]*?)\]\]>[\s\S]*?</root\s*>',
      caseSensitive: false,
    ).firstMatch(source);
    if (match == null) throw const FormatException('ratings_cdata_missing');
    final document = html_parser.parse(match.group(1)!);
    final table = document.querySelector('.f_c table.list');
    if (table == null) throw const FormatException('ratings_table_missing');
    final rows = table.querySelectorAll('tr');
    final header = _ratingHeader(rows);
    if (header == null) throw const FormatException('ratings_header_missing');
    final ratings = <ThreadPostRating>[];
    final headerIndex = rows.indexOf(header.$1);
    for (final row in rows.skip(headerIndex + 1)) {
      final cells = _cells(row);
      final max = [
        header.$2,
        header.$3,
        header.$4,
      ].reduce((a, b) => a > b ? a : b);
      if (cells.length <= max) continue;
      final score = _clean(cells[header.$2].text);
      final userCell = cells[header.$3];
      final user = _clean(userCell.text);
      if (score.isEmpty || user.isEmpty) continue;
      final profile = userCell.querySelector('a')?.attributes['href'];
      ratings.add(
        ThreadPostRating(
          userName: user,
          userId: RegExp(
            r'(?:uid-|uid=)(\d+)',
          ).firstMatch(profile ?? '')?.group(1),
          score:
              RegExp(
                r'[+-]?\s*\d+',
              ).firstMatch(score)?.group(0)?.replaceAll(' ', '') ??
              score,
          dateline: _clean(cells[header.$4].text),
          reason: header.$5 >= 0 && cells.length > header.$5
              ? _clean(cells[header.$5].text)
              : '',
        ),
      );
    }
    if (ratings.isEmpty) throw const FormatException('ratings_items_missing');
    final total = _normalizeTotalScore(
      _clean(
        document.querySelector('.o.pns')?.text ?? '',
      ).replaceFirst(RegExp(r'^总计\s*[:：]?\s*'), '').trim(),
    );
    return ThreadPostRatingsData(
      participantCount: ratings.length,
      totalScoreText: total.isEmpty ? _sumRatings(ratings) : total,
      ratings: List.unmodifiable(ratings),
    );
  }

  (html_dom.Element, int, int, int, int)? _ratingHeader(
    List<html_dom.Element> rows,
  ) {
    for (final row in rows) {
      final texts = _cells(row).map((cell) => _clean(cell.text)).toList();
      final score = texts.indexWhere((text) => text == '积分');
      final user = texts.indexWhere((text) => text.contains('用户名'));
      final time = texts.indexWhere((text) => text.contains('时间'));
      final reason = texts.indexWhere((text) => text.contains('理由'));
      if (score >= 0 && user >= 0 && time >= 0) {
        return (row, score, user, time, reason);
      }
    }
    return null;
  }

  List<html_dom.Element> _cells(html_dom.Element row) => row.children
      .where((child) => child.localName == 'td' || child.localName == 'th')
      .toList(growable: false);
  String _clean(String value) =>
      value.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  // Discuz rate_view.htm appends extcredits[id][unit] ("点") to total credits,
  // while the inline thread rating header omits the unit. Strip standalone
  // trailing "点"/"點" units after numbers so expanded headers match inline.
  String _normalizeTotalScore(String value) => _clean(
    value.replaceAllMapped(
      RegExp(r'([+-]?\d+)\s*[点點](?=\s|$)'),
      (match) => match.group(1)!,
    ),
  );
  String _sumRatings(List<ThreadPostRating> ratings) {
    final scores = ratings
        .map(
          (item) => int.tryParse(
            RegExp(r'[+-]?\d+').firstMatch(item.score)?.group(0) ?? '',
          ),
        )
        .whereType<int>()
        .toList();
    if (scores.isEmpty) return '';
    final total = scores.fold<int>(0, (sum, value) => sum + value);
    return '积分 ${total > 0 ? '+$total' : total}';
  }
}

final class DiscuzThreadPostLocatorRepository
    implements ThreadPostLocatorRepository {
  DiscuzThreadPostLocatorRepository({
    required ForumClientConfig config,
    required this.network,
    required this.requestProfiles,
    ThreadDetailHtmlParser? parser,
    this.handoffCoordinator,
  }) : _config = config,
       _parser =
           parser ?? ThreadDetailHtmlParser(siteOrigin: config.siteOrigin);

  final ForumClientConfig _config;
  final ForumClientNetwork network;
  final ForumRequestProfileResolver requestProfiles;
  final ThreadDetailHtmlParser _parser;
  final ThreadDetailHandoffCoordinator? handoffCoordinator;

  @override
  ThreadPostLocatorSourceCapabilities get capabilities => _locatorCapabilities;

  @override
  Future<
    DataReadResult<ThreadPostLocationData, ThreadPostLocatorReadCapabilities>
  >
  locate(
    ThreadPostLocationQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.networkFirst,
  }) async {
    if (!_positive(query.tid) || !_positive(query.pid)) {
      return _businessFailure('thread_post_location_query_invalid');
    }
    final handoffBoundary = await handoffCoordinator?.capture(query.tid);
    final uri = _config.siteOrigin.replace(
      path: '/forum.php',
      queryParameters: {
        'mod': 'redirect',
        'goto': 'findpost',
        'ptid': query.tid,
        'pid': query.pid,
        'mobile': '2',
      },
    );
    ForumResponse<Object?>? value;
    var requestUri = uri;
    // Discuz's findpost redirect drops mobile=2. Read each same-site hop via
    // the shared gateway so both the mobile request profile and Cookie state
    // apply to the final viewthread request too.
    for (var hop = 0; hop < 5; hop++) {
      final response = await network.send(
        ForumRequest(
          method: ForumRequestMethod.get,
          uri: requestUri,
          context: const ForumRequestContext(
            operation: 'thread.post.locate',
            pageKind: 'thread.detail',
          ),
          headers: requestProfiles
              .resolve(ForumRequestProfileKind.mobileHtml)
              .headers,
          followRedirects: false,
        ),
      );
      if (response case ForumTransportError<ForumResponse<Object?>>(
        :final failure,
      )) {
        return _failure(failure);
      }
      value =
          (response as ForumTransportSuccess<ForumResponse<Object?>>).response;
      if (!_sameSite(value.uri)) {
        return _parseFailure(
          'thread_post_location_cross_site',
          const FormatException('cross-site response'),
        );
      }
      if (!_isRedirect(value.statusCode)) break;
      if (hop == 4) {
        return _parseFailure(
          'thread_post_location_redirect_limit',
          const FormatException('redirect limit'),
        );
      }
      final location = _redirectLocation(value.headers);
      if (location == null) {
        return _parseFailure(
          'thread_post_location_response_unconfirmed',
          const FormatException('redirect location missing'),
        );
      }
      try {
        final destination = value.uri.resolve(location);
        if (!_sameSite(destination) || destination.userInfo.isNotEmpty) {
          return _parseFailure(
            'thread_post_location_cross_site',
            const FormatException('cross-site redirect'),
          );
        }
        requestUri = destination
            .replace(
              queryParameters: {...destination.queryParameters, 'mobile': '2'},
            )
            .removeFragment();
      } on FormatException catch (error) {
        return _parseFailure(
          'thread_post_location_response_unconfirmed',
          error,
        );
      }
    }
    try {
      final resolved = value!;
      if (resolved.statusCode == 401) {
        return const DataReadFailure(
          kind: DataReadFailureKind.unauthorized,
          code: 'thread_post_location_login_required',
          diagnosticMessage: 'thread_post_location_login_required',
        );
      }
      if (resolved.statusCode == 403) {
        return _businessFailure('thread_post_location_permission_denied');
      }
      final statusCode = resolved.statusCode;
      if (statusCode != null && statusCode >= 500) {
        return DataReadFailure(
          kind: DataReadFailureKind.server,
          code: 'thread_post_location_server_failed',
          statusCode: resolved.statusCode,
          diagnosticMessage: 'thread_post_location_server_failed',
        );
      }
      if (statusCode == null || statusCode < 200 || statusCode >= 300) {
        return _parseFailure(
          'thread_post_location_response_unconfirmed',
          const FormatException('unsuccessful final response'),
        );
      }
      if (resolved.body is! String) {
        throw const FormatException('thread_post_location_text_expected');
      }
      final document = DiscuzHtmlDocument.forResponse(resolved).document;
      if (document.querySelector('form[action*="mod=logging"]') != null &&
          document.querySelector('.viewthread .plc[id^="pid"]') == null) {
        return const DataReadFailure(
          kind: DataReadFailureKind.unauthorized,
          code: 'thread_post_location_login_required',
          diagnosticMessage: 'thread_post_location_login_required',
        );
      }
      final resolvedTid =
          resolved.uri.queryParameters['tid'] ??
          RegExp(
            r'^/?thread-(\d+)-\d+-\d+\.html$',
          ).firstMatch(resolved.uri.path)?.group(1);
      if (resolvedTid != query.tid) {
        return _parseFailure(
          'thread_post_location_identity_mismatch',
          const FormatException('identity mismatch'),
        );
      }
      // A mobile UA alone is not proof: Discuz's mobile=no cookie can select
      // desktop pagination. Discuz may append ordertype=1 itself when the
      // thread's default order is reversed, even though our request omits it.
      final orderType = resolved.uri.queryParameters['ordertype'];
      if (document.body?.id != 'forum' ||
          document.querySelector('.viewthread .plc[id^="pid"]') == null ||
          resolved.uri.queryParameters['mobile'] == 'no' ||
          (resolved.uri.queryParameters['authorid']?.isNotEmpty == true &&
              resolved.uri.queryParameters['authorid'] != '0') ||
          (orderType != null && orderType != '1') ||
          resolved.uri.queryParameters.containsKey('filter') ||
          resolved.uri.queryParameters.containsKey('viewpid') ||
          resolved.uri.queryParameters.containsKey('ppp')) {
        return _parseFailure(
          'thread_post_location_view_unconfirmed',
          const FormatException('unconfirmed mobile view'),
        );
      }
      final detail = _parser.parseDocument(
        document,
        fallbackTid: query.tid,
        fallbackPage: _pageFromUri(resolved.uri) ?? 1,
      );
      if (detail.tid.trim() != query.tid ||
          !detail.posts.any((post) => post.pid.trim() == query.pid)) {
        return _parseFailure(
          'thread_post_location_identity_mismatch',
          const FormatException('identity mismatch'),
        );
      }
      final page = detail.currentPage <= 0 ? 1 : detail.currentPage;
      // The parser's page and the final ordinary mobile URL must agree before
      // its parsed document can stand in for a normal detail read.
      final urlPage = _pageFromUri(resolved.uri) ?? 1;
      final handoff = page == urlPage
          ? await handoffCoordinator?.issue(
              boundary: handoffBoundary,
              tid: query.tid,
              pid: query.pid,
              page: page,
              detail: detail,
            )
          : null;
      return DataReadSuccess(
        data: ThreadPostLocationData(
          tid: query.tid,
          pid: query.pid,
          page: page,
          resolvedUri: resolved.uri,
          detailHandoff: handoff,
        ),
        capabilities: capabilities.toReadCapabilities(),
        metadata: const DataReadMetadata.network(),
      );
    } on FormatException catch (error) {
      return _parseFailure('thread_post_location_parse_failed', error);
    }
  }

  bool _sameSite(Uri uri) =>
      uri.scheme.toLowerCase() == _config.siteOrigin.scheme.toLowerCase() &&
      uri.host.toLowerCase() == _config.siteOrigin.host.toLowerCase() &&
      uri.port == _config.siteOrigin.port;

  bool _isRedirect(int? statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  String? _redirectLocation(Map<String, List<String>> headers) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() != 'location') continue;
      for (final value in entry.value) {
        if (value.trim().isNotEmpty) return value.trim();
      }
    }
    return null;
  }

  int? _pageFromUri(Uri uri) {
    final queryPage = int.tryParse(uri.queryParameters['page'] ?? '');
    if (queryPage != null && queryPage > 0) return queryPage;
    final pathPage = RegExp(
      r'thread-\d+-(\d+)-',
    ).firstMatch(uri.path)?.group(1);
    final parsed = int.tryParse(pathPage ?? '');
    return parsed != null && parsed > 0 ? parsed : null;
  }
}

final class DiscuzThreadAuthorPostRepository
    implements ThreadAuthorPostRepository {
  const DiscuzThreadAuthorPostRepository(
    this._api, {
    this.mapper = const ThreadDetailApiMapper(),
  });

  final DiscuzApiClient _api;
  final ThreadDetailApiMapper mapper;

  @override
  ThreadAuthorPostSourceCapabilities get capabilities => _authorCapabilities;

  @override
  Future<DataReadResult<ThreadAuthorPostPage, ThreadAuthorPostReadCapabilities>>
  load(
    ThreadAuthorPostQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.networkFirst,
  }) async {
    if (!_positive(query.tid) ||
        !_positive(query.authorId) ||
        query.page < 1 ||
        query.pageSize < 1) {
      return _businessFailure('thread_author_post_query_invalid');
    }
    final response = await _api.get(
      module: 'viewthread',
      queryParameters: {
        'version': '1',
        'tid': query.tid,
        'page': query.page,
        'ppp': query.pageSize,
        'authorid': query.authorId,
      },
    );
    if (response case ForumTransportError<ForumResponse<DiscuzApiEnvelope>>(
      :final failure,
    )) {
      return _failure(failure);
    }
    try {
      final variables =
          (response as ForumTransportSuccess<ForumResponse<DiscuzApiEnvelope>>)
              .response
              .body
              .variables;
      final detail = mapper.mapVariables(variables, page: query.page);
      final ids = <String>{};
      final valid =
          detail.tid.trim() == query.tid &&
          detail.currentPage == query.page &&
          detail.posts.every(
            (post) =>
                post.pid.trim().isNotEmpty &&
                ids.add(post.pid.trim()) &&
                post.authorId.trim() == query.authorId,
          );
      if (!valid) {
        throw const FormatException('thread_author_post_identity_invalid');
      }
      return DataReadSuccess(
        data: ThreadAuthorPostPage(
          tid: detail.tid,
          subject: detail.subject,
          posts: List.unmodifiable(detail.posts),
          currentPage: detail.currentPage,
          pageSize: detail.perPage <= 0 ? query.pageSize : detail.perPage,
          totalReplyHint: detail.replies,
          hasNext: detail.hasMore,
        ),
        capabilities: capabilities.toReadCapabilities(),
        metadata: const DataReadMetadata.network(),
      );
    } on FormatException catch (error) {
      return _parseFailure('thread_author_post_parse_failed', error);
    }
  }
}

void _unique(Iterable<String> ids, String code) {
  final seen = <String>{};
  for (final id in ids) {
    if (id.trim().isEmpty || !seen.add(id.trim())) throw FormatException(code);
  }
}

bool _positive(String value) => RegExp(r'^[1-9]\d*$').hasMatch(value.trim());

DataReadFailure<T, C> _failure<T, C>(ForumTransportFailure failure) =>
    DataReadFailure(
      kind: toReadFailureKind(failure.kind),
      code: failure.code,
      statusCode: failure.statusCode,
      diagnosticMessage: failure.code,
    );
DataReadFailure<T, C> _parseFailure<T, C>(String code, Object error) =>
    DataReadFailure(
      kind: DataReadFailureKind.parse,
      code: code,
      diagnosticMessage: error is FormatException
          ? error.message.toString()
          : code,
    );
DataReadFailure<T, C> _businessFailure<T, C>(String code) => DataReadFailure(
  kind: DataReadFailureKind.business,
  code: code,
  diagnosticMessage: code,
);

final _notificationCapabilities = ForumNotificationSourceCapabilities(
  values: DataCapabilitySet.supported(ForumNotificationCapability.values),
);
final _messageCapabilities = ForumPrivateMessageSourceCapabilities(
  values: DataCapabilitySet.supported(ForumPrivateMessageCapability.values),
);
final _stickerCapabilities = ForumStickerCatalogSourceCapabilities(
  values: DataCapabilitySet.supported(ForumStickerCatalogCapability.values),
);
final _ratingsCapabilities = ThreadPostRatingsSourceCapabilities(
  values: DataCapabilitySet.supported(ThreadPostRatingsCapability.values),
);
final _commentsCapabilities = ThreadPostCommentsSourceCapabilities(
  values: DataCapabilitySet.supported(ThreadPostCommentsCapability.values),
);
final _locatorCapabilities = ThreadPostLocatorSourceCapabilities(
  values: DataCapabilitySet.supported(ThreadPostLocatorCapability.values),
);
final _authorCapabilities = ThreadAuthorPostSourceCapabilities(
  values: DataCapabilitySet.supported(ThreadAuthorPostCapability.values),
);
