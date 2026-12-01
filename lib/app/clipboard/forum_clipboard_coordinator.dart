import 'dart:async';

import 'package:y300/core/clipboard/self_copy_fingerprint_registry.dart';
import 'package:y300/core/config/technical_storage_keys.dart';
import 'package:y300/core/preferences/preference_key.dart';
import 'package:y300/core/preferences/preferences_store.dart';

import 'forum_clipboard_link_policy.dart';

/// Owns at most one platform read and one deferred check. The host decides
/// foreground/focus/route availability and never puts those UI objects here.
final class ForumClipboardCoordinator {
  ForumClipboardCoordinator({
    required Future<String?> Function() readText,
    ForumClipboardLinkPolicy policy = const ForumClipboardLinkPolicy(),
    required SelfCopyFingerprintRegistry selfCopyRegistry,
    required PreferencesStore preferences,
    required void Function(ForumClipboardLinkCandidate?) onChanged,
  }) : _readText = readText,
       _policy = policy,
       _selfCopyRegistry = selfCopyRegistry,
       _preferences = preferences,
       _onChanged = onChanged;

  static const _lastHandledKey = PreferenceKey<String>(
    TechnicalStorageKeys.clipboardLastHandledTargetV1,
  );

  final Future<String?> Function() _readText;
  final ForumClipboardLinkPolicy _policy;
  final SelfCopyFingerprintRegistry _selfCopyRegistry;
  final PreferencesStore _preferences;
  final void Function(ForumClipboardLinkCandidate?) _onChanged;
  String? _lastHandled;
  late final Future<void> _historyReady = _restoreLastHandled();
  Future<void> _pendingWrite = Future<void>.value();
  ForumClipboardLinkCandidate? _candidate;
  Object? _owner;
  bool _ownerInitialized = false;
  bool _available = false;
  bool _pending = false;
  bool _reading = false;
  bool _disposed = false;
  int _readGeneration = 0;
  int _operationGeneration = 0;

  ForumClipboardLinkCandidate? get candidate => _candidate;
  bool get isReading => _reading;

  void updateEligibility({required bool available, required Object? owner}) {
    if (_disposed) return;
    final ownerChanged = _ownerInitialized && owner != _owner;
    final becameUnavailable = _available && !available;
    final hadWork = _pending || _reading || _candidate != null;
    _ownerInitialized = true;
    _owner = owner;
    _available = available;
    if (ownerChanged || becameUnavailable) {
      _readGeneration++;
      if (ownerChanged) cancelOperations();
      _pending = hadWork;
      _setCandidate(null);
    }
    _drain();
  }

  void requestCheck() {
    if (_disposed) return;
    _readGeneration++;
    cancelOperations();
    _pending = true;
    _setCandidate(null);
    _drain();
  }

  /// Real background/focus/auth changes retire navigation work. A route push
  /// only changes eligibility and deliberately does not call this method.
  void cancelOperations() {
    if (!_disposed) _operationGeneration++;
  }

  void markShown(ForumClipboardLinkCandidate candidate) {
    if (_isCurrent(candidate)) _remember(candidate.fingerprint);
  }

  void dismiss(ForumClipboardLinkCandidate candidate) {
    if (!_isCurrent(candidate)) return;
    _remember(candidate.fingerprint);
    _readGeneration++;
    cancelOperations();
    _pending = false;
    _setCandidate(null);
  }

  bool Function()? takeForOpen(ForumClipboardLinkCandidate candidate) {
    if (!_isCurrent(candidate)) return null;
    _remember(candidate.fingerprint);
    _readGeneration++;
    final generation = ++_operationGeneration;
    final owner = _owner;
    _pending = false;
    _setCandidate(null);
    // Availability can become false because this operation pushed its route.
    // The host separately cancels actual background and focus transitions.
    return () =>
        !_disposed && generation == _operationGeneration && owner == _owner;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _readGeneration++;
    _operationGeneration++;
    _pending = false;
    _candidate = null;
  }

  bool _isCurrent(ForumClipboardLinkCandidate candidate) =>
      !_disposed && _available && identical(candidate, _candidate);

  void _setCandidate(ForumClipboardLinkCandidate? candidate) {
    if (identical(_candidate, candidate)) return;
    _candidate = candidate;
    _onChanged(candidate);
  }

  Future<void> _restoreLastHandled() async {
    try {
      _lastHandled = await _preferences.read(_lastHandledKey);
    } on Object {
      // Clipboard suggestions can still work in memory if storage is unavailable.
    }
  }

  void _remember(String fingerprint) {
    if (_lastHandled == fingerprint) return;
    _lastHandled = fingerprint;
    // Older writes must finish before a newer target is saved.
    _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _preferences.write(_lastHandledKey, fingerprint);
      } on Object {
        // Keep the in-memory fingerprint even when it cannot be saved.
      }
    });
  }

  void _drain() {
    if (_disposed || !_available || !_pending || _reading) return;
    _pending = false;
    _reading = true;
    unawaited(_read(_readGeneration));
  }

  Future<void> _read(int generation) async {
    bool current() => !_disposed && _available && generation == _readGeneration;
    try {
      final text = await _readText();
      if (!current() || text == null) return;
      final candidate = _policy.resolve(text);
      // The bounded policy rejects oversized/nonmatching input before hashing
      // successful-write evidence for it.
      if (!current() ||
          candidate == null ||
          _selfCopyRegistry.containsText(text)) {
        return;
      }
      await _historyReady;
      if (!current() || _lastHandled == candidate.fingerprint) return;
      _setCandidate(candidate);
    } on Object {
      // Clipboard permissions, focus or plugin failures end this opportunity
      // quietly. A later user lifecycle opportunity can request a fresh read.
    } finally {
      _reading = false;
      _drain();
    }
  }
}
