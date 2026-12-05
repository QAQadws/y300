import 'package:flutter/material.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/presentation/widgets/cached_library_image.dart';
import 'package:y300/features/cache/presentation/widgets/delayed_image_loading_overlay.dart';
import 'package:y300/features/reader_shared/presentation/services/reader_image_session_store.dart';

/// Shared reader image that consumes session preparation before persistent
/// cache lookup and remote fallback.
///
/// Only this image subtree listens to local-path promotion and retry state.
/// The reader engine, list/page container, and zoom surface keep their
/// identities unchanged.
class ReaderSessionImage extends StatefulWidget {
  const ReaderSessionImage({
    super.key,
    required this.sessionBinding,
    required this.cacheRequest,
    required this.fit,
    required this.expectedDisplaySize,
    required this.placeholder,
    this.width,
    this.height,
    this.errorPlaceholder,
    this.imageReferer,
    this.loadingIndicatorColor,
    this.onImageResolved,
    this.onImageFailed,
    this.imageProviderOverride,
    this.remoteImageProviderOverride,
    this.retryToken = 0,
  });

  final ReaderImageSessionBinding sessionBinding;
  final ImageCacheRequest cacheRequest;
  final BoxFit fit;
  final Size expectedDisplaySize;
  final double? width;
  final double? height;
  final Widget placeholder;
  final Widget? errorPlaceholder;
  final String? imageReferer;
  final Color? loadingIndicatorColor;
  final ValueChanged<Size>? onImageResolved;
  final VoidCallback? onImageFailed;
  @visibleForTesting
  final ImageProvider? imageProviderOverride;
  @visibleForTesting
  final ImageProvider? remoteImageProviderOverride;
  final int retryToken;

  @override
  State<ReaderSessionImage> createState() => _ReaderSessionImageState();
}

class _ReaderSessionImageState extends State<ReaderSessionImage> {
  static const Duration _retryIndicatorDelay = Duration(milliseconds: 300);

  bool _allowRetryOnNextMount = false;

  @override
  void initState() {
    super.initState();
    widget.sessionBinding.addListener(_handleSessionChanged);
    if (widget.sessionBinding.syncExternalRetryToken(
      widget.retryToken,
      notify: false,
    )) {
      _allowRetryOnNextMount = true;
    }
  }

  @override
  void didUpdateWidget(covariant ReaderSessionImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionBinding != widget.sessionBinding) {
      oldWidget.sessionBinding.removeListener(_handleSessionChanged);
      widget.sessionBinding.addListener(_handleSessionChanged);
      _allowRetryOnNextMount = widget.sessionBinding.syncExternalRetryToken(
        widget.retryToken,
        notify: false,
      );
      return;
    }
    if (oldWidget.retryToken != widget.retryToken) {
      // Reconcile the external retry trigger into the shared session store
      // synchronously without re-entrant notifications during widget update.
      if (widget.sessionBinding.syncExternalRetryToken(
        widget.retryToken,
        notify: false,
      )) {
        _allowRetryOnNextMount = true;
      }
    }
  }

  @override
  void dispose() {
    widget.sessionBinding.removeListener(_handleSessionChanged);
    super.dispose();
  }

  void _handleSessionChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.sessionBinding.value;
    if (entry.isRetrying) {
      return DelayedImageLoadingOverlay(
        key: ValueKey<String>('reader-session-retrying-${entry.itemId}'),
        loadIdentity: Object.hash(widget.retryToken, entry.retryToken),
        isLoading: true,
        enabled: true,
        delay: _retryIndicatorDelay,
        color: widget.loadingIndicatorColor,
        isLoadActive: (_) => mounted && widget.sessionBinding.value.isRetrying,
        child: SizedBox(
          width: widget.width,
          height: widget.height,
          child: widget.placeholder,
        ),
      );
    }
    if (entry.isDisplayFailed) {
      return SizedBox(
        key: ValueKey<String>('reader-session-failed-${entry.itemId}'),
        width: widget.width,
        height: widget.height,
        child: widget.errorPlaceholder ?? widget.placeholder,
      );
    }
    final allowRetryOnInit = _allowRetryOnNextMount;
    _allowRetryOnNextMount = false;
    final effectiveRetryToken = entry.retryToken == 0
        ? widget.retryToken
        : Object.hash(widget.retryToken, entry.retryToken);
    return CachedLibraryImage(
      key: ValueKey<String>('reader-session-image-${entry.itemId}'),
      request: widget.cacheRequest,
      preferredLocalPath: entry.localPath,
      decodeDisplaySize: widget.expectedDisplaySize,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      placeholder: widget.placeholder,
      errorPlaceholder: widget.errorPlaceholder,
      referer: widget.imageReferer,
      onImageResolved: widget.onImageResolved,
      onFirstFrameRendered: (_) {
        final binding = widget.sessionBinding;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.sessionBinding != binding) {
            return;
          }
          binding.markDisplayRendered();
        });
      },
      onImageFailed: () {
        widget.sessionBinding.markDisplayFailed();
        widget.onImageFailed?.call();
      },
      onLocalPathResolved: widget.sessionBinding.promoteLocalPath,
      imageProviderOverride: widget.imageProviderOverride,
      remoteImageProviderOverride: widget.remoteImageProviderOverride,
      retryToken: effectiveRetryToken,
      allowRetryOnInit: allowRetryOnInit,
      showDelayedLoadingIndicator: true,
      loadingIndicatorColor: widget.loadingIndicatorColor,
      remoteDisplayPolicy: CachedImageRemoteDisplayPolicy.afterCacheWrite,
    );
  }
}
