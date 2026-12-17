import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../auth/application/auth_session_provider.dart';
import '../../auth/application/google_auth_gateway.dart';
import '../../dashboard/presentation/dashboard_screen.dart';
import 'graphite/graphite_onboarding.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  bool _signingIn = false;

  Future<void> _completeOnboarding() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_seen_onboarding', true);
    // First successful onboarding stamps the wallet "Joined" date.
    if (prefs.getString('wallet_joined_at') == null) {
      await prefs.setString(
        'wallet_joined_at',
        DateTime.now().toIso8601String(),
      );
    }

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 400),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, _, _) => const DashboardScreen(),
        transitionsBuilder: (_, Animation<double> animation, _, Widget child) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutQuint,
            ),
            child: child,
          );
        },
      ),
    );
  }

  Future<void> _signIn() async {
    if (_signingIn) return;
    _signingIn = true;
    try {
      final bool signedIn = await ref
          .read(authControllerProvider.notifier)
          .signInWithGoogle();
      if (signedIn) await _completeOnboarding();
    } on GoogleAuthFailure catch (e) {
      if (mounted) await _showAuthError(e.message);
    } catch (_) {
      if (mounted) await _showAuthError('Could not sign in. Try again.');
    } finally {
      _signingIn = false;
    }
  }

  Future<void> _showAuthError(String message) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Could not sign in'),
          content: Text(message),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Got it'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return GraphiteOnboarding(
      onSignIn: _signIn,
      onSkipSignIn: _completeOnboarding,
    );
  }
}
