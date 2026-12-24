import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import '../models/song.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';

class CoverArt extends StatelessWidget {
  final String url;
  final double size;
  final double radius;
  final int imageSize;
  final String? fallbackName;
  final bool circular;

  const CoverArt({
    super.key,
    required this.url,
    this.size = 48,
    this.radius = 8,
    this.imageSize = 240,
    this.fallbackName,
    this.circular = false,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = url.isNotEmpty ? coverAtSize(url, imageSize) : '';
    final borderRadius = circular
        ? BorderRadius.circular(size / 2)
        : BorderRadius.circular(radius);

    Widget placeholder() {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF25252B), Color(0xFF141418)],
          ),
        ),
        alignment: Alignment.center,
        child: fallbackName != null && fallbackName!.trim().isNotEmpty
            ? Text(
                initialOf(fallbackName!),
                style: TextStyle(
                  color: AppColors.text2,
                  fontSize: (size * 0.36).clamp(13, 36),
                  fontWeight: FontWeight.w700,
                ),
              )
            : Icon(
                Icons.music_note_rounded,
                color: AppColors.text3,
                size: (size * 0.42).clamp(16, 44),
              ),
      );
    }

    if (resolved.isEmpty) {
      return placeholder();
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: CachedNetworkImage(
        imageUrl: resolved,
        width: size,
        height: size,
        fit: BoxFit.cover,
        fadeInDuration: const Duration(milliseconds: 180),
        placeholder: (_, _) => placeholder(),
        errorWidget: (_, _, _) => placeholder(),
      ),
    );
  }
}
