import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:video_player/video_player.dart';

import '../infra/backend_api.dart';
import '../infra/bundled_lucky_gifts.dart';
import '../infra/gift_media_cache.dart';

class GiftMediaPreview extends StatefulWidget {
  const GiftMediaPreview({
    super.key,
    required this.backend,
    required this.videoKey,
    required this.assetKey,
    this.glbKey = '',
    this.localAsset = '',
    this.fit = BoxFit.cover,
    this.fullSize = false,
  });

  final BackendApi backend;
  final String videoKey;
  final String assetKey;
  final String glbKey;
  // Bundled image (e.g. the gold lamp): renders even with no network, so
  // a gift never shows a blank tile when its catalog call fails.
  final String localAsset;
  final BoxFit fit;
  // Big seat effect keeps the full-size art; small tiles use the
  // 256px thumb so the gift box never sits blank (2026-12-14).
  final bool fullSize;

  @override
  State<GiftMediaPreview> createState() => _GiftMediaPreviewState();
}

class _GiftMediaPreviewState extends State<GiftMediaPreview> {
  VideoPlayerController? _controller;
  bool _videoReady = false;
  // Disk-cached tile image (Tinni, 2026-12-07): once downloaded, the tile
  // PNG lives on the phone disk and shows instantly with no network.
  File? _cachedImageFile;

  @override
  void initState() {
    super.initState();
    _cachedImageFile = GiftMediaCache.instance.knownFileForKey(widget.assetKey);
    unawaited(_configureVideo());
    unawaited(_loadCachedImage());
  }

  @override
  void didUpdateWidget(covariant GiftMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoKey != widget.videoKey ||
        oldWidget.assetKey != widget.assetKey) {
      unawaited(_configureVideo());
    }
    if (oldWidget.assetKey != widget.assetKey) {
      _cachedImageFile = null;
      unawaited(_loadCachedImage());
    }
  }

  Future<void> _loadCachedImage() async {
    final key = widget.assetKey.trim();
    if (key.isEmpty) return;
    // Thumb first, always (2026-12-14): the seat effect plays for
    // about 1.4s, so a fresh full-size PNG never arrived in time and
    // the sent gift showed no photo in the room. The 256px thumb is
    // on screen first; the full-size art swaps in when it lands.
    final thumbFile = await GiftMediaCache.instance.fileFor(
      widget.backend,
      key,
    );
    if (!mounted || widget.assetKey.trim() != key) return;
    if (thumbFile != null) setState(() => _cachedImageFile = thumbFile);
    if (widget.fullSize) {
      final fullFile = await GiftMediaCache.instance.fileFor(
        widget.backend,
        key,
        fullSize: true,
      );
      if (!mounted || fullFile == null) return;
      if (widget.assetKey.trim() != key) return;
      setState(() => _cachedImageFile = fullFile);
    }
  }

  Future<void> _configureVideo() async {
    final old = _controller;
    _controller = null;
    _videoReady = false;
    if (mounted) setState(() {});
    if (old != null) {
      await old.dispose();
    }

    // A dedicated gift DP is the static tile art in the gift picker. Do not
    // download or play the animation clip behind that image.
    final key = widget.assetKey.trim().isNotEmpty ? '' : widget.videoKey.trim();
    if (key.isEmpty) return;

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.backend.fileUrl(key)),
      httpHeaders: widget.backend.fileHeaders,
    );
    _controller = controller;
    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(0);
      await controller.play();
      if (!mounted || _controller != controller) return;
      setState(() => _videoReady = true);
    } catch (_) {
      if (_controller == controller) {
        await controller.dispose();
        _controller = null;
        if (mounted) setState(() => _videoReady = false);
      }
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Bundled image wins: it renders with no network at all, so the gift
    // never shows a blank tile when the catalog call fails (Vinay,
    // 2026-11-23: paint ek dum hata de — the Magic Lamp is always gold).
    final localAsset = widget.localAsset.trim();
    if (localAsset.isNotEmpty) {
      return Image.asset(localAsset, fit: widget.fit);
    }

    // Bundled Lucky art (2026-12-18): Lucky gift app ke andar hai,
    // tile turant bundled image se — server wait nahi. Bade
    // overlay me bundled pehle dikhta hai, full-size server art
    // peeche se aakar upar swap ho jata hai (design wahi).
    final bundled = bundledLuckyAssetFor(widget.assetKey);
    if (bundled != null && !widget.fullSize) {
      return Image.asset(bundled, fit: widget.fit);
    }
    if (bundled != null && widget.fullSize) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(bundled, fit: widget.fit),
          _remoteArt(transparentUntilLoaded: true),
        ],
      );
    }
    return _remoteArt(transparentUntilLoaded: false);
  }

  Widget _remoteArt({required bool transparentUntilLoaded}) {
    final assetKey = widget.assetKey.trim();
    if (assetKey.isNotEmpty) {
      // Disk-cached tile (Tinni, 2026-12-07): Image.file when the PNG is
      // already on the phone disk, so the tile shows instantly. While it
      // downloads (or if the download failed) a blank box shows — never a
      // spinner, so the box never looks like a web page.
      final cachedFile = _cachedImageFile;
      if (cachedFile != null) {
        return Image.file(
          cachedFile,
          cacheWidth: 384,
          fit: widget.fit,
          // Thumb -> full-size swap (2026-12-14): keep the thumb on
          // screen until the full art is decoded. Without this the
          // seat gift went transparent/blank during the swap.
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _blankFallback(),
        );
      }
      if (transparentUntilLoaded && _cachedImageFile == null) {
        // Bundled art peeche dikh raha hai; full art disk me aate
        // hi upar aayega. Network thumb upar mat chadhao — wahi
        // design do baar load hoga, speed ghategi.
        return const SizedBox.shrink();
      }
      // Instant thumb (2026-12-14): while the permanent disk copy
      // downloads, the small thumb streams straight from this app's
      // public bucket prefix so the gift box shows photos at once
      // instead of sitting blank. The disk file replaces it when it
      // lands. No auth header to the bucket host (it answers 401);
      // backend URLs keep their session headers.
      final thumbUrl = widget.backend.giftThumbUrl(assetKey);
      final isPublicBucket =
          Uri.tryParse(thumbUrl)?.host == 'storage.googleapis.com';
      return Image.network(
        thumbUrl,
        fit: widget.fit,
        cacheWidth: 384,
        gaplessPlayback: true,
        headers: isPublicBucket ? null : widget.backend.fileHeaders,
        errorBuilder: (_, __, ___) => _blankFallback(),
      );
    }

    final controller = _controller;
    if (_videoReady && controller != null && controller.value.isInitialized) {
      final size = controller.value.size;
      return ClipRect(
        child: SizedBox.expand(
          child: FittedBox(
            fit: widget.fit,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: size.width <= 0 ? 1 : size.width,
              height: size.height <= 0 ? 1 : size.height,
              child: VideoPlayer(controller),
            ),
          ),
        ),
      );
    }

    final glbKey = widget.glbKey.trim();
    if (glbKey.isNotEmpty) {
      return ModelViewer(
        src: widget.backend.fileUrl(glbKey),
        alt: 'Tinni Star 3D gift',
        backgroundColor: const Color(0xFF21183F),
        autoRotate: true,
        autoPlay: true,
        ar: false,
        cameraControls: false,
        disableZoom: true,
        shadowIntensity: 0.8,
      );
    }

    return _blankFallback();
  }

  // No emoji anywhere in gift display (Vinay, 2026-12-07: emoji mat
  // laga) — a gift without art shows a blank box, never an emoji.
  Widget _blankFallback() => const SizedBox.shrink();
}
