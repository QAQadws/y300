import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/profile/data/providers/daily_sign_in_providers.dart';
import 'package:y300/features/profile/data/providers/daily_sign_in_storage_providers.dart';
import 'package:y300/features/profile/domain/daily_sign_in_attempt_ledger.dart';
import 'package:y300/features/auth/application/verified_session_owner.dart';

const _unchanged = Object();

/// The snapshot belongs to one verified session. The durable attempt record
/// belongs to the UID and therefore survives logout and process restart.
final class DailySignInViewState {
  const DailySignInViewState({
    this.owner,
    this.snapshot,
    this.readFailure,
    this.commandResult,
    this.attemptForumDay,
    this.automaticPolicy,
    this.checkpointState,
    this.autoEnabled,
    this.requiresExplicitRetry = false,
    this.isLoading = false,
    this.isSubmitting = false,
    this.isSavingAutoPreference = false,
    this.settingsUnavailable = false,
    this.checkpointUnavailable = false,
  });

  final VerifiedSessionOwner? owner;
  final ForumDailySignInSnapshot? snapshot;
  final DataReadFailure<
    ForumDailySignInSnapshot,
    ForumDailySignInReadCapabilities
  >?
  readFailure;
  final DataCommandResult<ForumDailySignInReceipt>? commandResult;
  final String? attemptForumDay;
  final DailySignInAutomaticPolicy? automaticPolicy;
  final DailySignInAttemptState? checkpointState;
  final bool? autoEnabled;
  final bool requiresExplicitRetry;
  final bool isLoading;
  final bool isSubmitting;
  final bool isSavingAutoPreference;
  final bool settingsUnavailable;
  final bool checkpointUnavailable;

  bool get storageUnavailable => settingsUnavailable || checkpointUnavailable;

  // A fresh forum date can release an older uncertain command after the
  // one-day pause. The previous command result alone cannot block forever.
  bool get needsExplicitRetry => requiresExplicitRetry;

  DailySignInViewState copyWith({
    Object? owner = _unchanged,
    Object? snapshot = _unchanged,
    Object? readFailure = _unchanged,
    Object? commandResult = _unchanged,
    Object? attemptForumDay = _unchanged,
    Object? automaticPolicy = _unchanged,
    Object? checkpointState = _unchanged,
    Object? autoEnabled = _unchanged,
    bool? requiresExplicitRetry,
    bool? isLoading,
    bool? isSubmitting,
    bool? isSavingAutoPreference,
    bool? settingsUnavailable,
    bool? checkpointUnavailable,
  }) => DailySignInViewState(
    owner: identical(owner, _unchanged)
        ? this.owner
        : owner as VerifiedSessionOwner?,
    snapshot: identical(snapshot, _unchanged)
        ? this.snapshot
        : snapshot as ForumDailySignInSnapshot?,
    readFailure: identical(readFailure, _unchanged)
        ? this.readFailure
        : readFailure
              as DataReadFailure<
                ForumDailySignInSnapshot,
                ForumDailySignInReadCapabilities
              >?,
    commandResult: identical(commandResult, _unchanged)
        ? this.commandResult
        : commandResult as DataCommandResult<ForumDailySignInReceipt>?,
    attemptForumDay: identical(attemptForumDay, _unchanged)
        ? this.attemptForumDay
        : attemptForumDay as String?,
    automaticPolicy: identical(automaticPolicy, _unchanged)
        ? this.automaticPolicy
        : automaticPolicy as DailySignInAutomaticPolicy?,
    checkpointState: identical(checkpointState, _unchanged)
        ? this.checkpointState
        : checkpointState as DailySignInAttemptState?,
    autoEnabled: identical(autoEnabled, _unchanged)
        ? this.autoEnabled
        : autoEnabled as bool?,
    requiresExplicitRetry: requiresExplicitRetry ?? this.requiresExplicitRetry,
    isLoading: isLoading ?? this.isLoading,
    isSubmitting: isSubmitting ?? this.isSubmitting,
    isSavingAutoPreference:
        isSavingAutoPreference ?? this.isSavingAutoPreference,
    settingsUnavailable: settingsUnavailable ?? this.settingsUnavailable,
    checkpointUnavailable: checkpointUnavailable ?? this.checkpointUnavailable,
  );
}

final dailySignInControllerProvider =
    NotifierProvider<DailySignInController, DailySignInViewState>(
      DailySignInController.new,
    );

/// Shared coordinator for the native panel and startup automation.
class DailySignInController extends Notifier<DailySignInViewState> {
  int _generation = 0;
  int _automaticEpoch = 0;
  Future<ForumDailySignInPreparationToken?>? _readFlight;
  Future<void>? _submitFlight;
  VerifiedSessionOwner? _submitFlightOwner;
  Future<void>? _automaticFlight;
  VerifiedSessionOwner? _automaticFlightOwner;
  bool _submittingAutomatically = false;
  ForumRequestCancellation? _readCancellation;
  ForumRequestCancellation? _submitCancellation;

  @override
  DailySignInViewState build() {
    final owner = ref.watch(verifiedSessionOwnerProvider);
    _generation++;
    _automaticEpoch++;
    _readCancellation?.cancel();
    _submitCancellation?.cancel();
    _readFlight = null;
    ref.onDispose(() {
      _generation++;
      _automaticEpoch++;
      _readCancellation?.cancel();
      _submitCancellation?.cancel();
    });
    if (owner != null) {
      final generation = _generation;
      unawaited(
        Future<void>.microtask(() async {
          if (!_isCurrent(owner, generation)) return;
          await _loadAutoPreference(owner, generation);
        }),
      );
    }
    return DailySignInViewState(
      owner: owner,
      isSubmitting:
          owner != null &&
          _submitFlight != null &&
          _submitFlightOwner?.uid == owner.uid,
    );
  }

  Future<void> _loadAutoPreference(
    VerifiedSessionOwner owner,
    int generation,
  ) async {
    try {
      final enabled = await ref
          .read(dailyAutoSignInSettingsProvider)
          .isEnabled(owner.uid);
      if (_isCurrent(owner, generation)) {
        state = state.copyWith(
          autoEnabled: enabled,
          settingsUnavailable: false,
        );
      }
    } on Object {
      if (_isCurrent(owner, generation)) {
        state = state.copyWith(autoEnabled: null, settingsUnavailable: true);
      }
    }
  }

  Future<void> setAutomaticEnabled(bool enabled) async {
    final owner = state.owner;
    if (owner == null || state.isSavingAutoPreference) return;
    if (!enabled) cancelAutomaticPending();
    final generation = _generation;
    final previous = state.autoEnabled;
    state = state.copyWith(autoEnabled: enabled, isSavingAutoPreference: true);
    try {
      await ref
          .read(dailyAutoSignInSettingsProvider)
          .setEnabled(owner.uid, enabled);
      if (_isCurrent(owner, generation)) {
        state = state.copyWith(
          isSavingAutoPreference: false,
          settingsUnavailable: false,
        );
      }
    } on Object {
      if (_isCurrent(owner, generation)) {
        state = state.copyWith(
          autoEnabled: previous,
          isSavingAutoPreference: false,
          settingsUnavailable: true,
        );
      }
    }
  }

  Future<void> ensureLoaded() async {
    if (state.owner == null ||
        state.snapshot != null ||
        state.readFailure != null) {
      return;
    }
    await refresh();
  }

  /// Explicit refreshes and startup checks share a network-only read.
  Future<void> refresh() {
    final owner = state.owner;
    if (owner == null) return Future<void>.value();
    if (state.isSubmitting) return _submitFlight ?? Future<void>.value();
    return _refreshPreparation(owner).then<void>((_) {});
  }

  Future<ForumDailySignInPreparationToken?> _refreshPreparation(
    VerifiedSessionOwner owner,
  ) {
    if (_readFlight != null) return _readFlight!;
    final future = _load(owner, _generation);
    _readFlight = future;
    return future.whenComplete(() {
      if (identical(_readFlight, future)) _readFlight = null;
    });
  }

  Future<ForumDailySignInPreparationToken?> _load(
    VerifiedSessionOwner owner,
    int generation, {
    ForumRequestCancellation? cancellation,
    bool prepare = true,
  }) async {
    final previous = state;
    cancellation ??= ForumRequestCancellation();
    _readCancellation = cancellation;
    state = state.copyWith(snapshot: null, readFailure: null, isLoading: true);
    late final DataReadResult<
      ForumDailySignInSnapshot,
      ForumDailySignInReadCapabilities
    >
    result;
    ForumDailySignInPreparationToken? token;
    try {
      final repository = ref.read(dailySignInRepositoryProvider);
      final query = ForumDailySignInQuery(
        userId: owner.uid,
        cancellation: cancellation,
      );
      if (prepare && repository is ForumDailySignInPreparationRepository) {
        final prepared =
            await (repository as ForumDailySignInPreparationRepository).prepare(
              query,
            );
        result = switch (prepared) {
          DataReadSuccess<
            ForumDailySignInPreparation,
            ForumDailySignInReadCapabilities
          >(
            :final data,
            :final capabilities,
            :final metadata,
          ) =>
            DataReadSuccess(
              data: data.snapshot,
              capabilities: capabilities,
              metadata: metadata,
            ),
          DataReadFailure<
            ForumDailySignInPreparation,
            ForumDailySignInReadCapabilities
          >
          failure =>
            failure.retype(),
        };
        token = prepared.dataOrNull?.token;
      } else {
        result = await repository.load(query);
      }
    } on Object {
      result = const DataReadFailure(
        kind: DataReadFailureKind.unknown,
        diagnosticMessage: 'daily_sign_in_read_failed',
      );
    }
    if (!_isCurrent(owner, generation)) return null;
    if (result
        case DataReadSuccess<
          ForumDailySignInSnapshot,
          ForumDailySignInReadCapabilities
        >(
          :final data,
          :final metadata,
        )
        when data.userId == owner.uid &&
            metadata.origin == DataReadOrigin.network &&
            metadata.freshness == DataReadFreshness.current) {
      DailySignInAutomaticPolicy? policy;
      DailySignInAttemptState? checkpointState;
      var checkpointUnavailable = false;
      try {
        final ledger = ref.read(dailySignInAttemptLedgerProvider);
        if (data.status == ForumDailySignInStatus.signed) {
          await ledger.markConfirmedSigned(
            userId: owner.uid,
            forumDay: data.forumDay,
          );
        }
        policy = await ledger.automaticPolicy(
          userId: owner.uid,
          forumDay: data.forumDay,
        );
        final checkpoint = await ledger.readCheckpoint(owner.uid);
        if (checkpoint?.forumDay == data.forumDay) {
          checkpointState = checkpoint?.state;
        }
      } on Object {
        checkpointUnavailable = true;
      }
      if (!_isCurrent(owner, generation)) return null;
      final sameAttemptDay = previous.attemptForumDay == data.forumDay;
      final keepPreviousUnknown =
          policy == DailySignInAutomaticPolicy.pausedPreviousDay &&
          previous.commandResult
              is DataCommandOutcomeUnknown<ForumDailySignInReceipt>;
      final keepDayChangedNotSent =
          previous.commandResult
              is DataCommandNotSent<ForumDailySignInReceipt> &&
          previous.commandResult?.failureOrNull?.code ==
              'daily_sign_in_forum_day_changed';
      final keepResult =
          sameAttemptDay || keepPreviousUnknown || keepDayChangedNotSent;
      state = state.copyWith(
        snapshot: data,
        readFailure: null,
        commandResult: keepResult ? previous.commandResult : null,
        attemptForumDay: keepResult ? previous.attemptForumDay : null,
        automaticPolicy: policy,
        checkpointState: checkpointState,
        // A successful read does not prove that a failed checkpoint write has
        // become durable. Keep this owner fail-closed until rebuilt.
        checkpointUnavailable:
            state.checkpointUnavailable || checkpointUnavailable,
        requiresExplicitRetry:
            policy != null && policy != DailySignInAutomaticPolicy.eligible,
        isLoading: false,
      );
      return token;
    }
    state = state.copyWith(
      snapshot: null,
      readFailure:
          result.failureOrNull ??
          const DataReadFailure<
            ForumDailySignInSnapshot,
            ForumDailySignInReadCapabilities
          >(
            kind: DataReadFailureKind.parse,
            diagnosticMessage: 'daily_sign_in_provenance_unverified',
          ),
      automaticPolicy: null,
      checkpointState: null,
      isLoading: false,
    );
    return null;
  }

  /// Concurrent automatic requests coalesce. The startup host owns the
  /// once-per-UID launch budget; this coordinator owns protocol safety.
  Future<void> triggerAutomatic() {
    final owner = state.owner;
    if (owner == null) return Future<void>.value();
    if (_automaticFlight case final flight?) {
      if (_automaticFlightOwner == owner) return flight;
      return flight.then((_) {
        if (state.owner == owner) return triggerAutomatic();
      });
    }
    final future = _runAutomatic(owner, _generation, _automaticEpoch);
    _automaticFlight = future;
    _automaticFlightOwner = owner;
    return future.whenComplete(() {
      if (identical(_automaticFlight, future)) {
        _automaticFlight = null;
        _automaticFlightOwner = null;
      }
    });
  }

  /// Backgrounding or disabling the switch cancels a not-yet-sent automatic
  /// request. A sent request remains uncertain and its checkpoint is kept.
  void cancelAutomaticPending() {
    _automaticEpoch++;
    if (_submittingAutomatically) _submitCancellation?.cancel();
  }

  Future<void> _runAutomatic(
    VerifiedSessionOwner owner,
    int generation,
    int epoch,
  ) async {
    if (!_automaticIsCurrent(owner, generation, epoch)) return;
    if (_submitFlight case final flight?) {
      final sameOwner = _submitFlightOwner == owner;
      await flight;
      if (sameOwner) return;
    }
    if (!_automaticIsCurrent(owner, generation, epoch)) return;
    bool enabled;
    try {
      enabled = await ref
          .read(dailyAutoSignInSettingsProvider)
          .isEnabled(owner.uid);
    } on Object {
      if (_isCurrent(owner, generation)) {
        state = state.copyWith(settingsUnavailable: true, autoEnabled: null);
      }
      return;
    }
    if (!_automaticIsCurrent(owner, generation, epoch)) return;
    state = state.copyWith(autoEnabled: enabled, settingsUnavailable: false);
    if (!enabled) return;
    if (_submitFlight case final flight?) {
      await flight;
      return;
    }
    final preparationToken = await _refreshPreparation(owner);
    if (!_automaticIsCurrent(owner, generation, epoch)) return;
    final snapshot = state.snapshot;
    if (snapshot == null ||
        snapshot.userId != owner.uid ||
        snapshot.status != ForumDailySignInStatus.unsigned ||
        state.isLoading ||
        state.readFailure != null ||
        state.checkpointUnavailable ||
        state.automaticPolicy != DailySignInAutomaticPolicy.eligible ||
        _submitFlight != null) {
      return;
    }
    await _startSubmit(
      owner,
      snapshot.forumDay,
      generation,
      automatic: true,
      automaticEpoch: epoch,
      preparationToken: preparationToken,
    );
  }

  /// Explicit retry is only accepted after the UI confirmation dialog.
  Future<void> submit({bool explicitlyRetryUnknown = false}) {
    if (_submitFlight != null) return _submitFlight!;
    final owner = state.owner;
    final snapshot = state.snapshot;
    if (owner == null ||
        snapshot == null ||
        snapshot.userId != owner.uid ||
        snapshot.status != ForumDailySignInStatus.unsigned ||
        state.isLoading ||
        state.isSubmitting ||
        state.storageUnavailable ||
        state.automaticPolicy == null ||
        (state.needsExplicitRetry && !explicitlyRetryUnknown)) {
      return Future<void>.value();
    }
    return _startSubmit(
      owner,
      snapshot.forumDay,
      _generation,
      automatic: false,
      manualOverride: explicitlyRetryUnknown,
    );
  }

  Future<void> _startSubmit(
    VerifiedSessionOwner owner,
    String forumDay,
    int generation, {
    required bool automatic,
    bool manualOverride = false,
    int? automaticEpoch,
    ForumDailySignInPreparationToken? preparationToken,
  }) {
    if (_submitFlight != null) return _submitFlight!;
    final future = _executeSubmit(
      owner,
      forumDay,
      generation,
      automatic: automatic,
      manualOverride: manualOverride,
      automaticEpoch: automaticEpoch,
      preparationToken: preparationToken,
    );
    _submitFlight = future;
    _submitFlightOwner = owner;
    return future.whenComplete(() {
      if (!identical(_submitFlight, future)) return;
      _submitFlight = null;
      _submitFlightOwner = null;
      _submittingAutomatically = false;
      _submitCancellation = null;
      if (_isCurrent(owner, generation)) {
        state = state.copyWith(isSubmitting: false);
      }
      if (ref.mounted &&
          state.owner?.uid == owner.uid &&
          state.owner != owner &&
          state.isSubmitting) {
        state = state.copyWith(isSubmitting: false);
        unawaited(refresh());
      }
    });
  }

  Future<void> _executeSubmit(
    VerifiedSessionOwner owner,
    String forumDay,
    int generation, {
    required bool automatic,
    required bool manualOverride,
    int? automaticEpoch,
    ForumDailySignInPreparationToken? preparationToken,
  }) async {
    final previousResult = state.commandResult;
    final previousAttemptDay = state.attemptForumDay;
    final previousRetryGuard = state.requiresExplicitRetry;
    final cancellation = ForumRequestCancellation();
    _submitCancellation = cancellation;
    _submittingAutomatically = automatic;
    state = state.copyWith(isSubmitting: true, requiresExplicitRetry: true);
    DailySignInAttemptReservation? reservation;
    var gateStorageFailure = false;
    late final DataCommandResult<ForumDailySignInReceipt> result;
    try {
      // Manual actions must prepare again after the user's click. Automatic
      // actions consume only the preparation shared with their initial read.
      if (!automatic &&
          ref.read(dailySignInRepositoryProvider)
              is ForumDailySignInPreparationRepository) {
        preparationToken = await _load(
          owner,
          generation,
          cancellation: cancellation,
        );
      }
      if (!_isCurrent(owner, generation) || cancellation.isCancelled) {
        result = const DataCommandNotSent(
          DataCommandFailure(
            kind: DataCommandFailureKind.cancelled,
            retryPolicy: DataCommandRetryPolicy.explicitOnly,
            code: 'daily_sign_in_cancelled_before_send',
            diagnosticMessage: 'daily_sign_in_cancelled_before_send',
          ),
        );
      } else if (state.readFailure != null) {
        result = const DataCommandNotSent(
          DataCommandFailure(
            kind: DataCommandFailureKind.parse,
            retryPolicy: DataCommandRetryPolicy.explicitOnly,
            code: 'daily_sign_in_preparation_failed',
            diagnosticMessage: 'daily_sign_in_preparation_failed',
          ),
        );
      } else {
        result = await ref
            .read(dailySignInCommandProvider)
            .execute(
              ForumDailySignInRequest(
                userId: owner.uid,
                expectedForumDay: forumDay,
                cancellation: cancellation,
                preparationToken: preparationToken,
                beforeSend: (attempt) async {
                  if (attempt.userId != owner.uid ||
                      attempt.forumDay != forumDay ||
                      cancellation.isCancelled ||
                      !_isCurrent(owner, generation) ||
                      (automatic && automaticEpoch != _automaticEpoch)) {
                    return ForumDailySignInSendAuthorization.suppress;
                  }
                  if (state.checkpointUnavailable) {
                    gateStorageFailure = true;
                    return ForumDailySignInSendAuthorization.unavailable;
                  }
                  if (automatic) {
                    try {
                      if (!await ref
                          .read(dailyAutoSignInSettingsProvider)
                          .isEnabled(owner.uid)) {
                        return ForumDailySignInSendAuthorization.suppress;
                      }
                    } on Object {
                      gateStorageFailure = true;
                      return ForumDailySignInSendAuthorization.unavailable;
                    }
                  }
                  try {
                    reservation = await ref
                        .read(dailySignInAttemptLedgerProvider)
                        .reserve(
                          userId: owner.uid,
                          forumDay: forumDay,
                          manualOverride: manualOverride,
                        );
                  } on Object {
                    gateStorageFailure = true;
                    return ForumDailySignInSendAuthorization.unavailable;
                  }
                  if (!_isCurrent(owner, generation) ||
                      cancellation.isCancelled ||
                      (automatic && automaticEpoch != _automaticEpoch)) {
                    return ForumDailySignInSendAuthorization.suppress;
                  }
                  return reservation == null
                      ? ForumDailySignInSendAuthorization.suppress
                      : ForumDailySignInSendAuthorization.allow;
                },
              ),
            );
      }
    } on Object {
      // An exception after the gate may mean that the GET reached the server.
      result = const DataCommandOutcomeUnknown(
        DataCommandFailure(
          kind: DataCommandFailureKind.unknown,
          retryPolicy: DataCommandRetryPolicy.explicitOnly,
          code: 'daily_sign_in_command_unconfirmed',
          diagnosticMessage: 'daily_sign_in_command_unconfirmed',
        ),
      );
    }

    var checkpointUnavailable =
        state.checkpointUnavailable || gateStorageFailure;
    if (reservation case final reserved?) {
      try {
        final ledger = ref.read(dailySignInAttemptLedgerProvider);
        if (result is DataCommandNotSent<ForumDailySignInReceipt>) {
          await ledger.settleNotSent(reserved);
        } else if (result is DataCommandApplied<ForumDailySignInReceipt>) {
          await ledger.markConfirmedSigned(
            userId: owner.uid,
            forumDay: forumDay,
          );
        } else {
          await ledger.markUnknown(reserved);
        }
      } on Object {
        // A failed settlement leaves the durable pending entry as a safe block.
        checkpointUnavailable = true;
      }
    }
    if (!_isCurrent(owner, generation)) return;
    final keepPreviousUnknown =
        result is DataCommandNotSent<ForumDailySignInReceipt> &&
        previousResult is DataCommandOutcomeUnknown<ForumDailySignInReceipt>;
    state = state.copyWith(
      commandResult: keepPreviousUnknown ? previousResult : result,
      attemptForumDay: keepPreviousUnknown ? previousAttemptDay : forumDay,
      requiresExplicitRetry:
          checkpointUnavailable ||
          result is! DataCommandNotSent<ForumDailySignInReceipt> ||
          previousRetryGuard,
      checkpointUnavailable: checkpointUnavailable,
    );
    // A positive read updates today's display only; it never upgrades an
    // uncalibrated command response to applied.
    if (result is! DataCommandNotSent<ForumDailySignInReceipt> &&
        result is! DataCommandUnsupported<ForumDailySignInReceipt> &&
        !cancellation.isCancelled) {
      // Bypass the public refresh join: this read belongs to the submission
      // flight itself, which stays locked until the read has completed.
      await _load(
        owner,
        generation,
        cancellation: cancellation,
        prepare: false,
      );
    }
  }

  bool _automaticIsCurrent(
    VerifiedSessionOwner owner,
    int generation,
    int epoch,
  ) => epoch == _automaticEpoch && _isCurrent(owner, generation);

  bool _isCurrent(VerifiedSessionOwner owner, int generation) =>
      ref.mounted &&
      generation == _generation &&
      ref.read(verifiedSessionOwnerProvider) == owner;
}
