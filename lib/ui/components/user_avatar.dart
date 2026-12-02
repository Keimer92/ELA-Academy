import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/avatar_store.dart';
import '../design/app_dialog.dart';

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
  final assets = await AvatarStore.available();
  if (!context.mounted) return null;
  final theme = Theme.of(context);
  final side =
      (MediaQuery.sizeOf(context).shortestSide - 180).clamp(220.0, 400.0);
  return showAppDialog<String>(
    context,
    title: 'Elegir avatar',
    subtitle: 'Elige uno de la galería o sube una imagen de tu dispositivo',
    icon: Icons.face_retouching_natural,
    maxWidth: side + 64,
    content: SizedBox(
      // El ancho fijo evita que `AlertDialog` intente calcular el ancho
      // intrínseco del `GridView`, que un viewport no puede devolver.
      width: side,
      height: side,
      child: GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: assets.length,
        itemBuilder: (itemCtx, i) {
          final asset = assets[i];
          final selected = asset == current;
          return InkWell(
            borderRadius: BorderRadius.circular(40),
            onTap: () => Navigator.of(itemCtx).pop(asset),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? theme.colorScheme.primary
                      : Colors.transparent,
                  width: 2.5,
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
    actions: [
      Builder(
        builder: (dialogCtx) => TextButton.icon(
          onPressed: () async {
            final path = await AvatarStore.pickFromDevice();
            if (path != null && dialogCtx.mounted) {
              Navigator.of(dialogCtx).pop(path);
            }
          },
          icon: const Icon(Icons.upload_file_outlined, size: 18),
          label: const Text('Subir imagen'),
        ),
      ),
      if (allowClear && current != null && current.isNotEmpty)
        Builder(
          builder: (dialogCtx) => TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(''),
            child: const Text('Quitar'),
          ),
        ),
      Builder(
        builder: (dialogCtx) => TextButton(
          onPressed: () => Navigator.of(dialogCtx).pop(),
          child: const Text('Cancelar'),
        ),
      ),
    ],
  );
}
