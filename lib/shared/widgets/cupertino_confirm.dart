import 'package:flutter/cupertino.dart';

/// Asks from the bottom edge before a destructive [action]. Dismissing the
/// sheet counts as cancelling.
Future<bool> showCupertinoConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final bool? confirmed = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (BuildContext ctx) => CupertinoActionSheet(
      title: Text(title),
      message: Text(message),
      actions: <CupertinoActionSheetAction>[
        CupertinoActionSheetAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(action),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(ctx).pop(false),
        child: const Text('Cancel'),
      ),
    ),
  );
  return confirmed ?? false;
}

/// The centred alert form of [showCupertinoConfirmSheet].
Future<bool> showCupertinoConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final bool? confirmed = await showCupertinoDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Text(message),
      actions: <Widget>[
        CupertinoDialogAction(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
