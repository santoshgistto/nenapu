import 'dart:js_interop';

import 'package:web/web.dart';

/// Copies the way pages did before browsers had a clipboard for them. It
/// still works on plain http, during a click.
bool copyInPage(String text) {
  final before = document.activeElement;
  final area = HTMLTextAreaElement()
    ..value = text
    ..readOnly = true;
  area.style
    ..position = 'fixed'
    ..opacity = '0';
  document.body!.append(area);
  try {
    area
      ..focus()
      ..select();
    return document.execCommand('copy');
  } on Object {
    return false;
  } finally {
    area.remove();
    if (before.isA<HTMLElement>()) (before! as HTMLElement).focus();
  }
}
