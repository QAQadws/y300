import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:y300/core/media/image_display_provider.dart';
import 'package:y300/core/media/encoded_image_dimension_probe.dart';
import 'package:y300/core/media/image_downscale_policy.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/domain/services/forum_image_precache_service.dart';
import 'package:y300/features/cache/domain/services/forum_image_request_resolver.dart';
import 'package:y300/features/cache/domain/services/image_cache_service.dart';

typedef ForumImageProviderBuilder = ImageProvider Function({
  required String localPath,
  required BoxFit fit,
  required Size? expectedDisplaySize,
  required double devicePixelRatio,
});

typedef ForumImagePrecacheInvoker = Future<void> Function(
  ImageProvider provider,
  ImageConfiguration config,
);

class DefaultForumImagePrecacheService
    implements
        ForumImagePrecacheService,
        BoundedForumImagePrecacheService,
        PrioritizedForumImagePrecacheService,
        RetryableForumImagePrecacheService {
  DefaultForumImagePrecacheService({
    required ImageCacheService imageCacheService,
    required ForumImageRequestResolver imageRequestResolver,
    int maxConcurrentDiskTasks = 2,
    int maxConcurrentDecodeTasks = 1,
    int highPriorityDiskBurst = 1,
    EncodedImageDimensionProbe? dimensionProbe,
    ForumImageProviderBuilder imageProviderBuilder =
        defaultForumPrecacheImageProviderBuilder,
    ForumImagePrecacheInvoker precacheInvoker =
        defaultForumImagePrecacheInvoker,
  }) : _imageCacheService = imageCacheService,
       _imageRequestResolver = imageRequestResolver,
       _dimensionProbe = dimensionProbe ?? SerialEncodedImageDimensionProbe(),
       _diskGate = _AsyncGate(
         maxConcurrentDiskTasks,
         highPriorityBurst: highPriorityDiskBurst,
       ),
       _decodeGate = _AsyncGate(maxConcurrentDecodeTasks),
       _imageProviderBuilder = imageProviderBuilder,
       _precacheInvoker = precacheInvoker;

  final ImageCacheService _imageCacheService;
  final ForumImageRequestResolver _imageRequestResolver;
  final EncodedImageDimensionProbe _dimensionProbe;
  final _AsyncGate _diskGate;
  final _AsyncGate _decodeGate;
  final ForumImageProviderBuilder _imageProviderBuilder;
  final ForumImagePrecacheInvoker _precacheInvoker;
  final Map<String, _SharedForumImageDecodeTask> _diskTasks = {};
  final Map<Object, _SharedForumImageDecodeTask> _decodeTasks = {};

  @override
  void allowRetry(ForumImageLoadSpec spec) {
    final service = _imageCacheService;
    if (service is! ImageCacheFailureControl) return;
    final request = _imageRequestResolver.resolveCacheRequest(spec);
    if (request != null) {
      (service as ImageCacheFailureControl).allowRetry(request);
    }
  }

  @override
  Future<ForumImagePrecacheResult> ensureDiskCached(ForumImageLoadSpec spec) {
    return _ensureDiskCachedForScope(
      spec,
      scope: null,
      priority: ForumImagePrecachePriority.normal,
    );
  }

  @override
  Future<ForumImagePrecacheResult> ensureDiskCachedScoped(
    ForumImageLoadSpec spec, {
    required ForumImageWorkScope scope,
  }) {
    return _ensureDiskCachedForScope(
      spec,
      scope: scope,
      priority: ForumImagePrecachePriority.normal,
    );
  }

  @override
  Future<ForumImagePrecacheResult> ensureDiskCachedPrioritized(
    ForumImageLoadSpec spec, {
    required ForumImageWorkScope scope,
    ForumImagePrecachePriority priority = ForumImagePrecachePriority.normal,
  }) {
    return _ensureDiskCachedForScope(spec, scope: scope, priority: priority);
  }

  Future<ForumImagePrecacheResult> _ensureDiskCachedForScope(
    ForumImageLoadSpec spec, {
    required ForumImageWorkScope? scope,
    required ForumImagePrecachePriority priority,
  }) {
    if (scope != null && !scope.isActive) {
      return Future<ForumImagePrecacheResult>.value(
        ForumImagePrecacheResult.cancelled,
      );
    }
    final request = _imageRequestResolver.resolveCacheRequest(spec);
    if (request == null) {
      return Future<ForumImagePrecacheResult>.value(
        const ForumImagePrecacheResult(
          success: false,
          failureReason: 'no_cache_request',
        ),
      );
    }
    final key = request.cacheKey.trim();
    if (key.isEmpty) {
      return Future<ForumImagePrecacheResult>.value(
        const ForumImagePrecacheResult(
          success: false,
          failureReason: 'empty_cache_key',
        ),
      );
    }
    final existing = _diskTasks[key];
    if (existing != null) {
      existing.addConsumer(() => scope == null || scope.isActive);
      if (priority == ForumImagePrecachePriority.high) {
        existing.promote();
      }
      return _resultForScope(existing.future, scope);
    }
    final shared = _SharedForumImageDecodeTask(
      () => scope == null || scope.isActive,
    );
    final ticket = _diskGate.enqueue(
      () => shared.hasActiveConsumer
          ? _ensureDiskCached(request)
          : Future.value(ForumImagePrecacheResult.cancelled),
      priority: priority,
    );
    final task = ticket.future.whenComplete(() {
      if (identical(_diskTasks[key], shared)) {
        _diskTasks.remove(key);
      }
    });
    shared.attach(future: task, promote: ticket.promote);
    _diskTasks[key] = shared;
    return _resultForScope(task, scope);
  }

  Future<ForumImagePrecacheResult> _resultForScope(
    Future<ForumImagePrecacheResult> task,
    ForumImageWorkScope? scope,
  ) async {
    final result = await task;
    return scope == null || scope.isActive
        ? result
        : ForumImagePrecacheResult.cancelled;
  }

  @override
  Future<ForumImagePrecacheResult> precacheDecoded({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    Size? expectedDisplaySize,
    int? maxDecodedBytes,
  }) {
    return _precacheDecodedForScope(
      context: context,
      spec: spec,
      expectedDisplaySize: expectedDisplaySize,
      scope: null,
      maxDecodedBytes: maxDecodedBytes,
      priority: ForumImagePrecachePriority.normal,
    );
  }

  @override
  Future<ForumImagePrecacheResult> precacheDecodedScoped({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    required ForumImageWorkScope scope,
    Size? expectedDisplaySize,
    int? maxDecodedBytes,
  }) {
    return _precacheDecodedForScope(
      context: context,
      spec: spec,
      expectedDisplaySize: expectedDisplaySize,
      scope: scope,
      maxDecodedBytes: maxDecodedBytes,
      priority: ForumImagePrecachePriority.normal,
    );
  }

  @override
  Future<ForumImagePrecacheResult> precacheDecodedPrioritized({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    required ForumImageWorkScope scope,
    Size? expectedDisplaySize,
    int? maxDecodedBytes,
    ForumImagePrecachePriority priority = ForumImagePrecachePriority.normal,
  }) {
    return _precacheDecodedForScope(
      context: context,
      spec: spec,
      expectedDisplaySize: expectedDisplaySize,
      scope: scope,
      maxDecodedBytes: maxDecodedBytes,
      priority: priority,
    );
  }

  Future<ForumImagePrecacheResult> _precacheDecodedForScope({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    required Size? expectedDisplaySize,
    required ForumImageWorkScope? scope,
    required int? maxDecodedBytes,
    required ForumImagePrecachePriority priority,
  }) async {
    if (scope != null && !scope.isActive) {
      return ForumImagePrecacheResult.cancelled;
    }
    final policy = _imageRequestResolver.resolveRenderPolicy(spec);
    if (policy.precacheMode == ForumImagePrecacheMode.none) {
      return const ForumImagePrecacheResult(
        success: false,
        failureReason: 'precache_disabled',
      );
    }
    final request = _imageRequestResolver.resolveCacheRequest(spec);
    final key = request?.cacheKey.trim();
    if (request == null || key == null || key.isEmpty) {
      return const ForumImagePrecacheResult(
        success: false,
        failureReason: 'no_cache_request',
      );
    }
    final disk = await _ensureDiskCachedForScope(
      spec,
      scope: scope,
      priority: priority,
    );
    if (scope != null && !scope.isActive) {
      return ForumImagePrecacheResult.cancelled;
    }
    final localPath = disk.localPath?.trim();
    if (!disk.success || localPath == null || localPath.isEmpty) {
      return ForumImagePrecacheResult(
        success: false,
        fromDiskCache: disk.fromDiskCache,
        diskCacheAttempted: disk.diskCacheAttempted,
        decodePrecacheAttempted: false,
        cacheKey: request.cacheKey,
        localPath: localPath,
        error: disk.error,
        failureReason: disk.failureReason ?? 'disk_cache_failed',
      );
    }
    if (!context.mounted) {
      return ForumImagePrecacheResult.cancelled;
    }
    bool requesterIsActive() =>
        context.mounted && (scope == null || scope.isActive);
    final devicePixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final config = createLocalImageConfiguration(context);
    final fit = _fitFor(spec);
    if (maxDecodedBytes != null) {
      final size = expectedDisplaySize;
      bool admitted =
          size != null &&
          size.width.isFinite &&
          size.width > 0 &&
          maxDecodedBytes > 0 &&
          fit != BoxFit.cover;
      if (admitted) {
        try {
          final intrinsic = await _dimensionProbe.probe(
            cacheKey: key,
            localPath: localPath,
          );
          if (!requesterIsActive()) return ForumImagePrecacheResult.cancelled;
          final bytes = estimateWidthBoundDecodedBytes(
            intrinsicSize: intrinsic,
            displaySize: size,
            devicePixelRatio: devicePixelRatio,
          );
          admitted = bytes != null && bytes <= maxDecodedBytes;
        } catch (_) {
          admitted = false;
        }
      }
      if (!requesterIsActive()) return ForumImagePrecacheResult.cancelled;
      if (!admitted) {
        return ForumImagePrecacheResult(
          success: true,
          fromDiskCache: disk.fromDiskCache,
          diskCacheAttempted: disk.diskCacheAttempted,
          cacheKey: key,
          localPath: localPath,
          failureReason: 'decode_admission_skipped',
        );
      }
    }
    final ImageProvider provider;
    final Object decodeKey;
    try {
      provider = _imageProviderBuilder(
        localPath: localPath,
        fit: fit,
        expectedDisplaySize: expectedDisplaySize,
        devicePixelRatio: devicePixelRatio,
      );
      decodeKey = await provider.obtainKey(config);
    } catch (error) {
      return ForumImagePrecacheResult.failed(
        error,
        failureReason: 'decode_provider_failed',
      );
    }
    if (!requesterIsActive()) return ForumImagePrecacheResult.cancelled;
    final existing = _decodeTasks[decodeKey];
    if (existing != null) {
      existing.addConsumer(requesterIsActive);
      if (priority == ForumImagePrecachePriority.high) {
        existing.promote();
      }
      final result = await existing.future;
      return requesterIsActive() ? result : ForumImagePrecacheResult.cancelled;
    }
    final sharedTask = _SharedForumImageDecodeTask(requesterIsActive);
    final ticket = _decodeGate.enqueue(
      () => _precacheDecoded(
        config: config,
        provider: provider,
        request: request,
        disk: disk,
        localPath: localPath,
        hasActiveConsumer: () => sharedTask.hasActiveConsumer,
      ),
      priority: priority,
    );
    final task = ticket.future.whenComplete(() {
      if (identical(_decodeTasks[decodeKey], sharedTask)) {
        _decodeTasks.remove(decodeKey);
      }
    });
    sharedTask.attach(future: task, promote: ticket.promote);
    _decodeTasks[decodeKey] = sharedTask;
    final result = await task;
    return requesterIsActive() ? result : ForumImagePrecacheResult.cancelled;
  }

  Future<ForumImagePrecacheResult> _ensureDiskCached(
    ImageCacheRequest request,
  ) async {
    try {
      final result = await _imageCacheService.ensureCached(request);
      return ForumImagePrecacheResult(
        success: result.success,
        fromDiskCache: result.fromCache,
        diskCacheAttempted: true,
        cacheKey: request.cacheKey,
        localPath: result.localPath,
        failureReason: result.success ? null : 'disk_cache_failed',
        handoff: result.handoff,
      );
    } catch (error) {
      return ForumImagePrecacheResult.failed(error, diskCacheAttempted: true);
    }
  }

  Future<ForumImagePrecacheResult> _precacheDecoded({
    required ImageConfiguration config,
    required ImageProvider provider,
    required ImageCacheRequest request,
    required ForumImagePrecacheResult disk,
    required String localPath,
    required bool Function() hasActiveConsumer,
  }) async {
    try {
      if (!hasActiveConsumer()) {
        return ForumImagePrecacheResult.cancelled;
      }
      await _precacheInvoker(provider, config);
      return ForumImagePrecacheResult(
        success: true,
        fromDiskCache: disk.fromDiskCache,
        decoded: true,
        diskCacheAttempted: disk.diskCacheAttempted,
        decodePrecacheAttempted: true,
        cacheKey: request.cacheKey,
        localPath: localPath,
        handoff: disk.handoff,
      );
    } catch (error) {
      return ForumImagePrecacheResult.failed(
        error,
        decodePrecacheAttempted: true,
      );
    }
  }

  BoxFit _fitFor(ForumImageLoadSpec spec) {
    final policy = _imageRequestResolver.resolveRenderPolicy(spec);
    return switch (policy.downscaleMode) {
      ForumImageDownscaleMode.coverAware => BoxFit.cover,
      _ => BoxFit.contain,
    };
  }
}

final class _SharedForumImageDecodeTask {
  _SharedForumImageDecodeTask(bool Function() firstConsumerIsActive)
    : _consumers = <bool Function()>[firstConsumerIsActive];

  final List<bool Function()> _consumers;
  late Future<ForumImagePrecacheResult> future;
  VoidCallback? _promoteQueued;

  bool get hasActiveConsumer => _consumers.any((isActive) => isActive());

  void attach({
    required Future<ForumImagePrecacheResult> future,
    required VoidCallback promote,
  }) {
    this.future = future;
    _promoteQueued = promote;
  }

  void promote() => _promoteQueued?.call();

  void addConsumer(bool Function() isActive) {
    _consumers.add(isActive);
  }
}

ImageProvider defaultForumPrecacheImageProviderBuilder({
  required String localPath,
  required BoxFit fit,
  required Size? expectedDisplaySize,
  required double devicePixelRatio,
}) {
  final size = expectedDisplaySize;
  if (size == null) {
    return FileImage(io.File(localPath));
  }
  return resolveDownscaledFileImageProvider(
    localPath: localPath,
    fit: fit,
    displaySize: size,
    devicePixelRatio: devicePixelRatio,
  );
}

Future<void> defaultForumImagePrecacheInvoker(
  ImageProvider provider,
  ImageConfiguration config,
) {
  final stream = provider.resolve(config);
  final completer = Completer<void>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (ImageInfo image, bool sync) {
      if (completer.isCompleted) {
        image.dispose();
        return;
      }
      completer.complete();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        image.dispose();
        stream.removeListener(listener);
      });
    },
    onError: (Object error, StackTrace? stackTrace) {
      if (!completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return completer.future;
}

class _GateTicket<T> {
  const _GateTicket({required this.future, required this.promote});

  final Future<T> future;
  final VoidCallback promote;
}

class _AsyncGate {
  _AsyncGate(int maxConcurrent, {int highPriorityBurst = 0})
    : _maxConcurrent = maxConcurrent <= 0 ? 1 : maxConcurrent,
      _highPriorityBurst = highPriorityBurst < 0 ? 0 : highPriorityBurst;

  final int _maxConcurrent;
  final int _highPriorityBurst;
  var _running = 0;
  final List<_QueuedTask<Object?>> _highQueue = <_QueuedTask<Object?>>[];
  final List<_QueuedTask<Object?>> _normalQueue = <_QueuedTask<Object?>>[];

  _GateTicket<T> enqueue<T>(
    Future<T> Function() task, {
    ForumImagePrecachePriority priority = ForumImagePrecachePriority.normal,
  }) {
    final completer = Completer<T>();
    final item = _QueuedTask<T>(task, completer) as _QueuedTask<Object?>;
    if (priority == ForumImagePrecachePriority.high) {
      _highQueue.add(item);
    } else {
      _normalQueue.add(item);
    }
    _drain();
    return _GateTicket<T>(
      future: completer.future,
      promote: () => _promote(item),
    );
  }

  void _promote(_QueuedTask<Object?> item) {
    final index = _normalQueue.indexOf(item);
    if (index < 0) {
      return;
    }
    _normalQueue.removeAt(index);
    _highQueue.add(item);
    _drain();
  }

  void _drain() {
    while (_highQueue.isNotEmpty &&
        _running < _maxConcurrent + _highPriorityBurst) {
      final item = _highQueue.removeAt(0);
      _running += 1;
      unawaited(_runItem(item));
    }
    while (_normalQueue.isNotEmpty && _running < _maxConcurrent) {
      final item = _normalQueue.removeAt(0);
      _running += 1;
      unawaited(_runItem(item));
    }
  }

  Future<void> _runItem(_QueuedTask<Object?> item) async {
    try {
      final result = await item.task();
      item.complete(result);
    } catch (error, stackTrace) {
      item.completeError(error, stackTrace);
    } finally {
      _running -= 1;
      _drain();
    }
  }
}

class _QueuedTask<T> {
  _QueuedTask(this.task, this.completer);

  final Future<T> Function() task;
  final Completer<T> completer;

  void complete(Object? value) {
    completer.complete(value as T);
  }

  void completeError(Object error, StackTrace stackTrace) {
    completer.completeError(error, stackTrace);
  }
}
