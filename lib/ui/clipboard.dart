import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flashshare/logs/log_store.dart';
import 'package:flashshare/ui/toast.dart';

/// Copies [text] to the clipboard, reporting failures instead of leaking an
/// unhandled Future (clipboard access can be denied on insecure web origins).
Future<bool> copyTextToClipboard(BuildContext context, String text,
    {String? successMessage}) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    if (successMessage != null && context.mounted) {
      showToast(context, successMessage);
    }
    return true;
  } catch (e, st) {
    AppLog.error('Clipboard write failed: $e', stack: st, source: 'ui');
    if (context.mounted) showToast(context, 'Could not copy to clipboard');
    return false;
  }
}
