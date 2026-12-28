import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/avatar_store.dart';
import 'selfie_camera_page.dart';
import '../design/app_icons.dart';

/// Resuelve el valor guardado por [AvatarStore] a un `ImageProvider`:
/// - `data:image/...` → imagen subida, guardada en base64 (sincroniza).
/// - `assets/...` → avatar de la galería empaquetada.
/// - cualquier otra ruta → archivo local (compatibilidad con versiones previas).
ImageProvider? avatarImageProvider(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return null;
  if (v.startsWith('data:image/')) {
    final bytes = AvatarStore.bytesFor(v);
    return bytes == null ? null : MemoryImage(bytes);
  }
  if (v.startsWith('assets/')) return AssetImage(v);
  return FileImage(File(v));
}

class UserAvatar extends StatelessWidget {
  final String? username;
  final double size;
  final Color? color;
  final Color? textColor;

  const UserAvatar({
    super.key,
    required this.username,
    this.size = 36,
    this.color,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: AvatarStore.revision,
      builder: (context, _, _) {
        final provider = avatarImageProvider(AvatarStore.of(username));
        final initial = (username == null || username!.trim().isEmpty)
            ? '?'
            : username!.trim()[0].toUpperCase();
        // `CircleAvatar` dibuja siempre un círculo: con `ClipOval` el avatar
        // salía ovalado cuando el campo de login lo comprimía en alto.
        return CircleAvatar(
          radius: size / 2,
          backgroundColor: color ?? theme.colorScheme.primaryContainer,
          backgroundImage: provider,
          onBackgroundImageError: provider == null ? null : (_, _) {},
          child: provider != null
              ? null
              : Text(
                  initial,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: size * 0.4,
                    color: textColor ?? theme.colorScheme.primary,
                  ),
                ),
        );
      },
    );
  }
}

Future<String?> showAvatarPicker(
  BuildContext context, {
  String? current,
  bool allowClear = true,
}) async {
  final grouped = await AvatarStore.availableGrouped();
  final formal = grouped['formal'] ?? const <String>[];
  final anime = grouped['anime'] ?? const <String>[];
  if (!context.mounted) return null;
  final side =
      (MediaQuery.sizeOf(context).shortestSide - 180).clamp(220.0, 400.0);
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.18),
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final cs = theme.colorScheme;
      final isDark = theme.brightness == Brightness.dark;
      final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;
      var category = current != null && anime.contains(current)
          ? 'anime'
          : 'formal';
      if (category == 'formal' && formal.isEmpty) category = 'anime';

      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final assets = category == 'formal' ? formal : anime;
          Widget categoryChip(String label, String value, int count) {
            final selected = category == value;
            return Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => setModalState(() => category = value),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? cs.primaryContainer.withValues(alpha: 0.6)
                        : cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: selected
                          ? cs.primary
                          : cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    '$label ($count)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected ? cs.primary : cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            );
          }

          return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: side + 40,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.5)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                  blurRadius: 30,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [cs.primary, headerEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: cs.onPrimary.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: AppIcon(Icons.face_retouching_natural,
                            size: 21, color: cs.onPrimary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Galería de avatares',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                                color: cs.onPrimary.withValues(alpha: 0.82),
                              ),
                            ),
                            Text(
                              'Elegir avatar',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Elige uno de la galería o sube una imagen de tu dispositivo',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            categoryChip('Formales', 'formal', formal.length),
                            const SizedBox(width: 8),
                            categoryChip('Anime', 'anime', anime.length),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: side,
                          height: side,
                          child: GridView.builder(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 10,
                            ),
                            itemCount: assets.length,
                            itemBuilder: (itemCtx, i) {
                              final asset = assets[i];
                              final selected = asset == current;
                              return InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => Navigator.of(itemCtx).pop(asset),
                                child: Container(
                                  padding: const EdgeInsets.all(2.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: selected
                                        ? cs.primaryContainer
                                            .withValues(alpha: 0.5)
                                        : cs.surfaceContainerLow,
                                    border: Border.all(
                                      color: selected
                                          ? cs.primary
                                          : cs.outlineVariant
                                              .withValues(alpha: 0.5),
                                      width: selected ? 2.5 : 1,
                                    ),
                                  ),
                                  child: ClipOval(
                                    child: Image.asset(asset, fit: BoxFit.cover),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (!kIsWeb &&
                            defaultTargetPlatform == TargetPlatform.android) ...[
                          FilledButton.icon(
                            onPressed: () async {
                              final shot = await showSelfieCamera(ctx);
                              if (shot != null && ctx.mounted) {
                                Navigator.of(ctx).pop(shot);
                              }
                            },
                            icon: const AppIcon(Icons.photo_camera_outlined,
                                size: 17),
                            label: const Text('Tomar selfie'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(44),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        OutlinedButton.icon(
                          onPressed: () async {
                            final path = await AvatarStore.pickFromDevice();
                            if (path != null && ctx.mounted) {
                              Navigator.of(ctx).pop(path);
                            }
                          },
                          icon: const AppIcon(Icons.upload_file_outlined,
                              size: 17),
                          label: const Text('Subir imagen'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        if (allowClear && current != null && current.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => Navigator.of(ctx).pop(''),
                            icon: AppIcon(Icons.delete_outline_rounded,
                                size: 16, color: cs.error),
                            label: Text(
                              'Quitar avatar',
                              style: TextStyle(
                                  color: cs.error, fontSize: 12.5),
                            ),
                          ),
                        const SizedBox(height: 6),
                        OutlinedButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Cancelar'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
        },
      );
    },
  );
}
