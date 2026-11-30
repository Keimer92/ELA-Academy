import 'package:flutter/material.dart';

import '../../services/avatar_store.dart';
import '../design/app_dialog.dart';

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
        final asset = AvatarStore.of(username);
        final initial = (username == null || username!.trim().isEmpty)
            ? '?'
            : username!.trim()[0].toUpperCase();
        final fallback = Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color ?? theme.colorScheme.primaryContainer,
          ),
          child: Center(
            child: Text(
              initial,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: size * 0.4,
                color: textColor ?? theme.colorScheme.primary,
              ),
            ),
          ),
        );
        if (asset == null) return fallback;
        return ClipOval(
          child: Image.asset(
            asset,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      },
    );
  }
}

Future<String?> showAvatarPicker(BuildContext context, {String? current, bool allowClear = true}) async {
  final assets = await AvatarStore.available();
  if (!context.mounted) return null;
  final theme = Theme.of(context);
  final side = (MediaQuery.sizeOf(context).shortestSide - 180).clamp(220.0, 400.0);
  return showAppDialog<String>(
    context,
    title: 'Elegir avatar',
    subtitle: 'Se usa en tu perfil y en la barra superior',
    icon: Icons.face_retouching_natural,
    maxWidth: side + 64,
    content: SizedBox(
      height: side,
      child: GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: assets.length,
        itemBuilder: (_, i) {
          final asset = assets[i];
          final selected = asset == current;
          return InkWell(
            borderRadius: BorderRadius.circular(40),
            onTap: () => Navigator.of(context).pop(asset),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? theme.colorScheme.primary : Colors.transparent,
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
      if (allowClear && current != null && current.isNotEmpty)
        TextButton(
          onPressed: () => Navigator.of(context).pop(''),
          child: const Text('Quitar'),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
    ],
  );
}
