import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/tags/data/providers/tag_providers.dart';

class YamiboTagThreadPageArgs {
  const YamiboTagThreadPageArgs({
    required this.tagId,
    this.page = 1,
    this.title = '',
  });

  final String tagId;
  final int page;
  final String title;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is YamiboTagThreadPageArgs &&
        other.tagId == tagId &&
        other.page == page &&
        other.title == title;
  }

  @override
  int get hashCode => Object.hash(tagId, page, title);
}

class YamiboTagThreadPageState {
  const YamiboTagThreadPageState({
    required this.tagId,
    required this.page,
    required this.title,
    required this.isLoadingPage,
    this.data,
    this.capabilities,
    this.metadata,
    this.failure,
    this.errorMessage,
    this.isPageLoadError = false,
    this.pageErrorRevision = 0,
  });

  final String tagId;
  final int page;
  final String title;
  final bool isLoadingPage;
  final ForumTagDirectoryData? data;
  final ForumTagDirectoryReadCapabilities? capabilities;
  final DataReadMetadata? metadata;
  final DataReadFailure<
    ForumTagDirectoryData,
    ForumTagDirectoryReadCapabilities
  >?
  failure;
  final String? errorMessage;
  final bool isPageLoadError;
  final int pageErrorRevision;

  YamiboTagThreadPageState copyWith({
    String? tagId,
    int? page,
    String? title,
    bool? isLoadingPage,
    ForumTagDirectoryData? data,
    ForumTagDirectoryReadCapabilities? capabilities,
    DataReadMetadata? metadata,
    DataReadFailure<ForumTagDirectoryData, ForumTagDirectoryReadCapabilities>?
    failure,
    String? errorMessage,
    bool? isPageLoadError,
    int? pageErrorRevision,
    bool clearError = false,
  }) {
    return YamiboTagThreadPageState(
      tagId: tagId ?? this.tagId,
      page: page ?? this.page,
      title: title ?? this.title,
      isLoadingPage: isLoadingPage ?? this.isLoadingPage,
      data: data ?? this.data,
      capabilities: capabilities ?? this.capabilities,
      metadata: metadata ?? this.metadata,
      failure: clearError ? null : (failure ?? this.failure),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isPageLoadError: clearError
          ? false
          : (isPageLoadError ?? this.isPageLoadError),
      pageErrorRevision: pageErrorRevision ?? this.pageErrorRevision,
    );
  }

  factory YamiboTagThreadPageState.initial(YamiboTagThreadPageArgs args) {
    return YamiboTagThreadPageState(
      tagId: args.tagId,
      page: args.page,
      title: args.title,
      isLoadingPage: false,
    );
  }
}

final yamiboTagThreadPageControllerProvider = AsyncNotifierProvider.autoDispose
    .family<
      YamiboTagThreadPageController,
      YamiboTagThreadPageState,
      YamiboTagThreadPageArgs
    >((args) => YamiboTagThreadPageController(args));

class YamiboTagThreadPageController
    extends AsyncNotifier<YamiboTagThreadPageState> {
  YamiboTagThreadPageController(this._args);

  final YamiboTagThreadPageArgs _args;
  int _requestGeneration = 0;

  @override
  FutureOr<YamiboTagThreadPageState> build() {
    _requestGeneration++;
    ref.onDispose(() => _requestGeneration++);
    return _load(
      ForumTagDirectoryQuery(tagId: _args.tagId, page: _args.page),
      previous: null,
      cachePolicy: CacheLoadPolicy.cacheFirst,
      isPageLoad: false,
    );
  }

  Future<void> refresh() async {
    final current = state.value ?? YamiboTagThreadPageState.initial(_args);
    final query = ForumTagDirectoryQuery(
      tagId: current.tagId,
      page: current.data?.pagination.currentPage ?? current.page,
    );
    final generation = ++_requestGeneration;
    if (current.data == null) {
      state = const AsyncLoading();
    } else {
      state = AsyncData(
        current.copyWith(isLoadingPage: false, clearError: true),
      );
    }
    final next = await AsyncValue.guard(
      () => _load(
        query,
        previous: current,
        cachePolicy: CacheLoadPolicy.networkFirst,
        isPageLoad: false,
      ),
    );
    if (!ref.mounted || generation != _requestGeneration) {
      return;
    }
    state = next;
  }

  Future<void> loadPage(int page) async {
    final current = state.value ?? YamiboTagThreadPageState.initial(_args);
    final pagination = current.data?.pagination;
    final currentPage = pagination?.currentPage ?? current.page;
    final lastPage = pagination?.totalPages;
    if (current.data == null ||
        current.isLoadingPage ||
        page < 1 ||
        page == pagination?.currentPage ||
        (lastPage != null && page > lastPage) ||
        (pagination?.hasNext == false && page > currentPage) ||
        (pagination?.hasPrevious == false && page < currentPage)) {
      return;
    }
    final generation = ++_requestGeneration;
    state = AsyncData(current.copyWith(isLoadingPage: true, clearError: true));
    final next = await _load(
      ForumTagDirectoryQuery(tagId: current.tagId, page: page),
      previous: current,
      cachePolicy: CacheLoadPolicy.cacheFirst,
      isPageLoad: true,
    );
    if (!ref.mounted || generation != _requestGeneration) {
      return;
    }
    state = AsyncData(next);
  }

  Future<YamiboTagThreadPageState> _load(
    ForumTagDirectoryQuery query, {
    required YamiboTagThreadPageState? previous,
    required CacheLoadPolicy cachePolicy,
    required bool isPageLoad,
  }) async {
    DataReadResult<ForumTagDirectoryData, ForumTagDirectoryReadCapabilities>
    result;
    try {
      result = await ref
          .read(forumTagDirectoryRepositoryProvider)
          .load(query, cachePolicy: cachePolicy);
    } on Object {
      result = const DataReadFailure(
        kind: DataReadFailureKind.unknown,
        code: 'tag_read_failed',
        diagnosticMessage: 'tag_read_failed',
      );
    }
    if (result case DataReadSuccess<
      ForumTagDirectoryData,
      ForumTagDirectoryReadCapabilities
    >(
      :final data,
      :final capabilities,
      :final metadata,
    )) {
      return YamiboTagThreadPageState(
        tagId: data.tag.id,
        page: data.pagination.currentPage,
        title: data.tag.name ?? _args.title,
        isLoadingPage: false,
        data: data,
        capabilities: capabilities,
        metadata: metadata,
      );
    }
    final failure = result.failureOrNull!;
    final retain =
        failure.kind != DataReadFailureKind.unauthorized &&
        failure.kind != DataReadFailureKind.business;
    if (!retain) {
      return YamiboTagThreadPageState.initial(_args).copyWith(
        page: query.page,
        isLoadingPage: false,
        failure: failure,
        errorMessage: failure.diagnosticMessage,
        isPageLoadError: false,
      );
    }
    final base = previous ?? YamiboTagThreadPageState.initial(_args);
    final isRetainedPageError = isPageLoad && previous?.data != null;
    return base.copyWith(
      isLoadingPage: false,
      failure: failure,
      errorMessage: failure.diagnosticMessage,
      isPageLoadError: isRetainedPageError,
      pageErrorRevision: isRetainedPageError
          ? base.pageErrorRevision + 1
          : base.pageErrorRevision,
    );
  }
}
