import 'package:flutter/foundation.dart';
import 'package:y300/features/cache/domain/services/forum_image_precache_service.dart';
import 'package:y300/features/reader_shared/domain/continuous_image/continuous_image.dart';
import 'package:y300/features/reader_shared/domain/image_session/reader_image_session.dart';

enum ReaderImageSessionStatus { idle, retrying, diskReady, decoded, failed }

@immutable
class ReaderImageSessionEntry {
  const ReaderImageSessionEntry({
    required this.readerOwnerId,
    required this.itemId,
    required this.imageIndex,
    required this.sourceUrl,
    required this.cacheKey,
    required this.generation,
    this.localPath,
    this.status = ReaderImageSessionStatus.idle,
    this.decoded = false,
    this.failureReason,
    this.retryToken = 0,
    this.displayFailed = false,
    this.lastExternalRetryToken,
  });

  final String readerOwnerId;
  final String itemId;
  final int imageIndex;
  final String sourceUrl;
  final String cacheKey;
  final int generation;
  final String? localPath;
  final ReaderImageSessionStatus status;
  final bool decoded;
  final String? failureReason;
  final int retryToken;

  /// Whether this image is in a confirmed display-level failure state for the
  /// current [retryToken] (either from display failure or a failed retry).
  final bool displayFailed;

  /// Last external retry token observed by [ReaderSessionImage], retained in
  /// the session store so tokens bumped while a row is recycled still apply on
  /// remount.
  final int? lastExternalRetryToken;

  bool get isRetrying => status == ReaderImageSessionStatus.retrying;

  bool get isFailed => status == ReaderImageSessionStatus.failed;

  bool get isDisplayFailed =>
      status == ReaderImageSessionStatus.failed &&
      displayFailed &&
      localPath == null;

  ReaderImageSessionEntry copyWith({
    String? localPath,
    bool clearLocalPath = false,
    ReaderImageSessionStatus? status,
    bool? decoded,
    String? failureReason,
    bool clearFailureReason = false,
    int? retryToken,
    bool? displayFailed,
    int? lastExternalRetryToken,
  }) {
    return ReaderImageSessionEntry(
      readerOwnerId: readerOwnerId,
      itemId: itemId,
      imageIndex: imageIndex,
      sourceUrl: sourceUrl,
      cacheKey: cacheKey,
      generation: generation,
      localPath: clearLocalPath ? null : (localPath ?? this.localPath),
      status: status ?? this.status,
      decoded: decoded ?? this.decoded,
      failureReason: clearFailureReason
          ? null
          : (failureReason ?? this.failureReason),
      retryToken: retryToken ?? this.retryToken,
      displayFailed: displayFailed ?? this.displayFailed,
      lastExternalRetryToken:
          lastExternalRetryToken ?? this.lastExternalRetryToken,
    );
  }
}

class ReaderImageSessionBinding
    implements ValueListenable<ReaderImageSessionEntry> {
  const ReaderImageSessionBinding._({
    required ReaderImageSessionStore store,
    required _SessionEntryNotifier notifier,
  }) : _store = store,
       _notifier = notifier;

  final ReaderImageSessionStore _store;
  final _SessionEntryNotifier _notifier;

  @override
  ReaderImageSessionEntry get value => _notifier.value;

  @override
  void addListener(VoidCallback listener) => _notifier.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _notifier.removeListener(listener);

  bool promoteLocalPath(String? localPath) {
    return _store.promoteLocalPath(
      readerOwnerId: value.readerOwnerId,
      itemId: value.itemId,
      generation: value.generation,
      localPath: localPath,
    );
  }

  bool markDisplayFailed() {
    return _store.markDisplayFailed(
      readerOwnerId: value.readerOwnerId,
      itemId: value.itemId,
      generation: value.generation,
    );
  }

  bool markDisplayRendered() {
    return _store.markDisplayRendered(
      readerOwnerId: value.readerOwnerId,
      itemId: value.itemId,
      generation: value.generation,
    );
  }

  bool syncExternalRetryToken(int externalRetryToken, {bool notify = true}) {
    return _store.syncExternalRetryToken(
      readerOwnerId: value.readerOwnerId,
      itemId: value.itemId,
      generation: value.generation,
      externalRetryToken: externalRetryToken,
      notify: notify,
    );
  }
}

/// Session-local image preparation state.
///
/// It stores paths and preparation status only. Decoded bitmaps remain owned by
/// Flutter's ImageCache. Every binding is scoped by owner and generation so a
/// late result from a previous chapter cannot mutate the current reader UI.
class ReaderImageSessionStore {
  String? _readerOwnerId;
  int _generation = 0;
  final Map<String, _ReaderImageSessionSlot> _slots =
      <String, _ReaderImageSessionSlot>{};
  bool _disposed = false;

  String? get readerOwnerId => _readerOwnerId;
  int get generation => _generation;

  void startSession({
    required String readerOwnerId,
    required int generation,
    required Iterable<ContinuousImageItem> items,
  }) {
    if (_disposed) {
      return;
    }
    if (_readerOwnerId == readerOwnerId && _generation == generation) {
      return;
    }
    for (final slot in _slots.values) {
      slot.notifier.dispose();
    }
    _slots.clear();
    _readerOwnerId = readerOwnerId;
    _generation = generation;
    for (final item in items) {
      _slots[item.id] = _createSlot(item);
    }
  }

  ReaderImageSessionBinding bindingFor(
    ContinuousImageItem item, {
    String? initialLocalPath,
  }) {
    if (_disposed || _readerOwnerId != item.ownerId) {
      throw StateError(
        'Reader image session is not active for ${item.ownerId}',
      );
    }
    final slot = _slots.putIfAbsent(item.id, () => _createSlot(item));
    final normalizedPath = _normalize(initialLocalPath);
    if (normalizedPath != null && slot.notifier.value.localPath == null) {
      slot.notifier.value = slot.notifier.value.copyWith(
        localPath: normalizedPath,
        status: ReaderImageSessionStatus.diskReady,
        displayFailed: false,
        clearFailureReason: true,
      );
    }
    return slot.binding;
  }

  bool applyPreloadResult({
    required String readerOwnerId,
    required String itemId,
    required int generation,
    required String sourceUrl,
    required String? cacheKey,
    required ReaderImageSessionPreloadKind kind,
    required ForumImagePrecacheResult result,
    bool isRetry = false,
  }) {
    if (!_isCurrent(readerOwnerId, generation)) {
      return false;
    }
    final slot = _slots[itemId];
    if (slot == null || !_matches(slot.notifier.value, sourceUrl, cacheKey)) {
      return false;
    }
    final current = slot.notifier.value;
    final localPath = _normalize(result.localPath);
    if (!result.success) {
      if (current.isRetrying) {
        if (!isRetry) {
          // A late failure from an older background preload must not abort an
          // explicit in-flight retry or flash the retry button prematurely.
          return false;
        }
        slot.notifier.value = current.copyWith(
          clearLocalPath: true,
          status: ReaderImageSessionStatus.failed,
          decoded: false,
          failureReason: result.failureReason,
          displayFailed: true,
        );
        return true;
      }
      if (current.localPath != null || current.decoded) {
        return true;
      }
      final next = current.copyWith(
        status: ReaderImageSessionStatus.failed,
        decoded: false,
        failureReason: result.failureReason,
      );
      if (next.status == current.status &&
          next.decoded == current.decoded &&
          next.failureReason == current.failureReason) {
        return true;
      }
      slot.notifier.value = next;
      return true;
    }
    final decoded =
        current.decoded ||
        result.decoded ||
        kind == ReaderImageSessionPreloadKind.decoded;
    final status = decoded
        ? ReaderImageSessionStatus.decoded
        : ReaderImageSessionStatus.diskReady;
    final next = current.copyWith(
      localPath: localPath,
      status: status,
      decoded: decoded,
      displayFailed: false,
      clearFailureReason: true,
    );
    if (next.localPath == current.localPath &&
        next.status == current.status &&
        next.decoded == current.decoded &&
        next.displayFailed == current.displayFailed &&
        next.failureReason == current.failureReason) {
      return true;
    }
    slot.notifier.value = next;
    return true;
  }

  bool beginRetry({
    required String readerOwnerId,
    required String itemId,
    required int generation,
  }) {
    if (!_isCurrent(readerOwnerId, generation)) {
      return false;
    }
    final slot = _slots[itemId];
    if (slot == null) {
      return false;
    }
    final current = slot.notifier.value;
    if (current.isRetrying) {
      return false;
    }
    slot.notifier.value = current.copyWith(
      status: ReaderImageSessionStatus.retrying,
      decoded: false,
      displayFailed: false,
      clearFailureReason: true,
      retryToken: current.retryToken + 1,
    );
    return true;
  }

  /// Reconciles an external retry token (such as comic automatic recovery
  /// bumping its revision token) into the shared session state.
  ///
  /// Returns `true` when the token changed from a previously observed value
  /// while the entry was in a confirmed display-failure state.
  bool syncExternalRetryToken({
    required String readerOwnerId,
    required String itemId,
    required int generation,
    required int externalRetryToken,
    bool notify = true,
  }) {
    if (!_isCurrent(readerOwnerId, generation)) {
      return false;
    }
    final slot = _slots[itemId];
    if (slot == null) {
      return false;
    }
    final current = slot.notifier.value;
    final previous = current.lastExternalRetryToken;
    if (previous == null) {
      final initialized = current.copyWith(
        lastExternalRetryToken: externalRetryToken,
      );
      if (notify) {
        slot.notifier.value = initialized;
      } else {
        slot.notifier.setValueSilently(initialized);
      }
      return false;
    }
    if (previous == externalRetryToken) {
      return false;
    }
    if (current.isRetrying) {
      final updated = current.copyWith(
        lastExternalRetryToken: externalRetryToken,
      );
      if (notify) {
        slot.notifier.value = updated;
      } else {
        slot.notifier.setValueSilently(updated);
      }
      return false;
    }
    final wasDisplayFailed = current.isDisplayFailed;
    final next = current.copyWith(
      status: current.localPath != null
          ? (current.decoded
                ? ReaderImageSessionStatus.decoded
                : ReaderImageSessionStatus.diskReady)
          : ReaderImageSessionStatus.idle,
      displayFailed: false,
      clearFailureReason: true,
      retryToken: current.retryToken + 1,
      lastExternalRetryToken: externalRetryToken,
    );
    if (notify) {
      slot.notifier.value = next;
    } else {
      slot.notifier.setValueSilently(next);
    }
    return wasDisplayFailed;
  }

  bool finishRetryFailed({
    required String readerOwnerId,
    required String itemId,
    required int generation,
    String? failureReason,
  }) {
    if (!_isCurrent(readerOwnerId, generation)) {
      return false;
    }
    final slot = _slots[itemId];
    if (slot == null) {
      return false;
    }
    final current = slot.notifier.value;
    if (!current.isRetrying) {
      return false;
    }
    slot.notifier.value = current.copyWith(
      clearLocalPath: true,
      status: ReaderImageSessionStatus.failed,
      decoded: false,
      failureReason: failureReason,
      displayFailed: true,
    );
    return true;
  }

  bool markDisplayFailed({
    required String readerOwnerId,
    required String itemId,
    required int generation,
  }) {
    if (!_isCurrent(readerOwnerId, generation)) {
      return false;
    }
    final slot = _slots[itemId];
    if (slot == null) {
      return false;
    }
    final current = slot.notifier.value;
    if (current.isRetrying) {
      return false;
    }
    if (current.status == ReaderImageSessionStatus.failed &&
        current.displayFailed &&
        current.localPath == null &&
        !current.decoded) {
      return true;
    }
    slot.notifier.value = current.copyWith(
      clearLocalPath: true,
      status: ReaderImageSessionStatus.failed,
      decoded: false,
      displayFailed: true,
    );
    return true;
  }

  bool markDisplayRendered({
    required String readerOwnerId,
    required String itemId,
    required int generation,
  }) {
    if (!_isCurrent(readerOwnerId, generation)) {
      return false;
    }
    final slot = _slots[itemId];
    if (slot == null) {
      return false;
    }
    final current = slot.notifier.value;
    if (current.isRetrying) {
      return false;
    }
    if (current.status == ReaderImageSessionStatus.decoded &&
        current.decoded &&
        !current.displayFailed &&
        current.failureReason == null) {
      return true;
    }
    slot.notifier.value = current.copyWith(
      status: ReaderImageSessionStatus.decoded,
      decoded: true,
      displayFailed: false,
      clearFailureReason: true,
    );
    return true;
  }

  bool isItemRetrying({
    required String readerOwnerId,
    required String itemId,
    required int generation,
  }) {
    if (!_isCurrent(readerOwnerId, generation)) {
      return false;
    }
    return _slots[itemId]?.notifier.value.isRetrying ?? false;
  }

  List<int> failedItemIndices() {
    if (_disposed || _slots.isEmpty) {
      return const <int>[];
    }
    final indices = <int>[];
    for (final slot in _slots.values) {
      final entry = slot.notifier.value;
      if (entry.status == ReaderImageSessionStatus.failed) {
        indices.add(entry.imageIndex);
      }
    }
    indices.sort();
    return indices;
  }

  bool promoteLocalPath({
    required String readerOwnerId,
    required String itemId,
    required int generation,
    required String? localPath,
  }) {
    final normalizedPath = _normalize(localPath);
    if (normalizedPath == null || !_isCurrent(readerOwnerId, generation)) {
      return false;
    }
    final slot = _slots[itemId];
    if (slot == null) {
      return false;
    }
    final current = slot.notifier.value;
    if (current.isRetrying) {
      return false;
    }
    if (current.localPath == normalizedPath &&
        current.status != ReaderImageSessionStatus.failed &&
        !current.displayFailed) {
      return true;
    }
    slot.notifier.value = current.copyWith(
      localPath: normalizedPath,
      status: current.decoded
          ? ReaderImageSessionStatus.decoded
          : ReaderImageSessionStatus.diskReady,
      displayFailed: false,
      clearFailureReason: true,
    );
    return true;
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    for (final slot in _slots.values) {
      slot.notifier.dispose();
    }
    _slots.clear();
    _readerOwnerId = null;
  }

  _ReaderImageSessionSlot _createSlot(ContinuousImageItem item) {
    final notifier = _SessionEntryNotifier(
      ReaderImageSessionEntry(
        readerOwnerId: _readerOwnerId ?? item.ownerId,
        itemId: item.id,
        imageIndex: item.index,
        sourceUrl: item.url,
        cacheKey: item.cacheKey,
        generation: _generation,
      ),
    );
    return _ReaderImageSessionSlot(
      notifier: notifier,
      binding: ReaderImageSessionBinding._(store: this, notifier: notifier),
    );
  }

  bool _isCurrent(String readerOwnerId, int generation) {
    return !_disposed &&
        _readerOwnerId == readerOwnerId &&
        _generation == generation;
  }

  bool _matches(
    ReaderImageSessionEntry entry,
    String sourceUrl,
    String? cacheKey,
  ) {
    final normalizedKey = _normalize(cacheKey);
    return entry.sourceUrl == sourceUrl &&
        (normalizedKey == null ||
            entry.cacheKey.isEmpty ||
            entry.cacheKey == normalizedKey);
  }

  String? _normalize(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

class _ReaderImageSessionSlot {
  const _ReaderImageSessionSlot({
    required this.notifier,
    required this.binding,
  });

  final _SessionEntryNotifier notifier;
  final ReaderImageSessionBinding binding;
}

class _SessionEntryNotifier extends ChangeNotifier
    implements ValueListenable<ReaderImageSessionEntry> {
  _SessionEntryNotifier(this._value);

  ReaderImageSessionEntry _value;

  @override
  ReaderImageSessionEntry get value => _value;

  set value(ReaderImageSessionEntry next) {
    if (_value == next) {
      return;
    }
    _value = next;
    notifyListeners();
  }

  void setValueSilently(ReaderImageSessionEntry next) {
    _value = next;
  }
}
