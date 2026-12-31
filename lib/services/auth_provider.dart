import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'analytics.dart';
import 'auth_service.dart';
import 'avatar_store.dart';
import 'logo_store.dart';
import 'welcome_store.dart';

final authStateProvider = StateProvider<AuthUser?>((ref) => null);

final authInitProvider = FutureProvider<bool>((ref) async {
  await initAuth();
  final user = await checkAuth();
  ref.read(authStateProvider.notifier).state = user;
  // Sin sesión guardada, descartar la identidad que quedara del arranque
  // anterior (p. ej. un login sin «recordar»).
  if (user == null) await Analytics.setUser(null);
  await AvatarStore.load();
  await LogoStore.load();
  await WelcomeStore.load();
  return true;
});
