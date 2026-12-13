import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../infra/gift_media_cache.dart';

/// An image loaded from a direct URL through the phone disk cache
/// (Tinni, 2026-12-07): the first show downloads it once and saves it
/// permanently; every later show reads it from the disk file, never from
/// the server again. While downloading (or when the download fails) the
/// [fallback] shows — never a loading spinner.
class DiskCachedImage extends StatefulWidget {
  const DiskCachedImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.alignment = Alignment.center,
    this.filterQuality = FilterQuality.low,
    this.fallback,
  });

  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final AlignmentGeometry alignment;
  final FilterQuality filterQuality;
  final Widget? fallback;

  @override
  State<DiskCachedImage> createState() => _DiskCachedImageState();
}

class _DiskCachedImageState extends State<DiskCachedImage> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _file = GiftMediaCache.instance.knownFileForUrl(widget.url);
    _load();
  }

  @override
  void didUpdateWidget(covariant DiskCachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _file = null;
      _load();
    }
  }

  Future<void> _load() async {
    final url = widget.url.trim();
    if (url.isEmpty) return;
    final file = await GiftMediaCache.instance.fileForUrl(url);
    if (!mounted || widget.url.trim() != url) return;
    setState(() => _file = file);
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file != null) {
      return Image.file(
        file,
        cacheWidth: 512,
        fit: widget.fit,
        width: widget.width,
        height: widget.height,
        alignment: widget.alignment,
        filterQuality: widget.filterQuality,
        errorBuilder: (_, _, _) => widget.fallback ?? const SizedBox.shrink(),
      );
    }
    return widget.fallback ?? const SizedBox.shrink();
  }
}
