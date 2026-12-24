import 'package:material_ui/material_ui.dart';

/// Says something in passing at the bottom of the screen, in place of
/// whatever was being said before.
void showNotice(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
