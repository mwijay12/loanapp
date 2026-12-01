import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../services/api_service.dart';
import 'inventory_provider.dart';

/// Leaves the session, everywhere, the same way.
///
/// This logic used to be copy-pasted into five screens and the copies had
/// drifted. The one in the Operations sheet cleared *nothing* and only
/// navigated to `/login`, so the auth guard - which still saw a real role -
/// turned the router straight back around to the dashboard. The row was dead,
/// and the only exit that worked was the one inside Settings, because that copy
/// happened to clear the role as well.
///
/// Two things have to happen together, and neither is optional:
///
/// 1. The providers are dropped first, so the guard lets `/login` through.
/// 2. The token on disk is revoked. Supabase persists it, and `main` restores it
///    at launch - so a sign-out that only cleared memory signed the previous
///    person back in after the app was closed and reopened. On a shared counter
///    terminal that is the next staff member starting inside somebody else's
///    account.
///
/// The network call is not awaited: the reader has already left the screen, and
/// a failed revocation must not trap them inside the app. [ApiService.signOut]
/// reports its own failure.
Future<void> signOutAndLeave(BuildContext context, WidgetRef ref) async {
  ref.read(userRoleProvider.notifier).clearSession();
  ref.read(signedInNameProvider.notifier).state = null;
  ref.read(signedInBranchProvider.notifier).state = null;
  ref.read(signedInAvatarProvider.notifier).state = null;

  if (context.mounted) context.go('/login');

  unawaited(ApiService().signOut());
}
