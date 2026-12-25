import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

extension FindNapi on CommonFinders {
  Finder byNapi(NapiPose pose) => byWidgetPredicate(
    (widget) => widget is Napi && widget.pose == pose,
    description: 'Napi, ${pose.name}',
  );
}
