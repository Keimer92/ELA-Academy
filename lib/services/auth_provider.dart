import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_service.dart';
import 'avatar_store.dart';
import 'logo_store.dart';
import 'welcome_store.dart';

final authStateProvider = StateProvider<AuthUser?>((ref) => null);

final authInitProvider = FutureProvider<bool>((ref) async {
  await initAuth();
  ref.read(authStateProvider.notifier).state = await checkAuth();
  await AvatarStore.load();
  await LogoStore.load();
  await WelcomeStore.load();
  return true;
});
