import 'package:material_ui/material_ui.dart';

/// Something that can be done about a notice.
typedef NoticeAction = ({String label, VoidCallback onPressed});

/// Says something in passing at the bottom of the screen, in place of
/// whatever was being said before. With an [action] it stays a little
/// longer, so that there is time to use it.
void showNotice(BuildContext context, String text, {NoticeAction? action}) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          persist: false,
          duration: Duration(seconds: action == null ? 4 : 7),
          action: action == null
              ? null
              : SnackBarAction(
                  label: action.label,
                  onPressed: action.onPressed,
                ),
        ),
      );
