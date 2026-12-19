import 'package:flutter/material.dart';
import 'package:fluttertoast/fluttertoast.dart';

void _snack(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 2),
    ));
}

/// Lightweight feedback toast. Uses fluttertoast where available and falls
/// back to a SnackBar if the platform plugin is missing or fails, so feedback
/// never becomes an unhandled async error (notably on web).
void showToast(BuildContext context, String message) {
  try {
    Fluttertoast.showToast(
      msg: message,
      toastLength: Toast.LENGTH_SHORT,
      gravity: ToastGravity.BOTTOM,
      timeInSecForIosWeb: 2,
    ).then((ok) {
      if (ok == false && context.mounted) _snack(context, message);
    }, onError: (_) {
      if (context.mounted) _snack(context, message);
    });
  } catch (_) {
    if (context.mounted) _snack(context, message);
  }
}
