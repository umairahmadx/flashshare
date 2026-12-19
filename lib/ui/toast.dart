import 'package:flutter/material.dart';

/// Lightweight feedback toast. Uses the active ScaffoldMessenger so it works
/// consistently on Android, web and in widget tests without a platform plugin.
void showToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 2),
      behavior: SnackBarBehavior.floating,
    ));
}
