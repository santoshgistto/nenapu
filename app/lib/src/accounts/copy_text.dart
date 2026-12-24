import 'package:flutter/services.dart';

import 'copy_text_other.dart' if (dart.library.js_interop) 'copy_text_web.dart';

/// Puts [text] on the clipboard. Returns whether that worked.
Future<bool> copyText(String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  } on Object {
    // Browsers offer this only on https, and a server at home usually
    // has none.
    return copyInPage(text);
  }
}
