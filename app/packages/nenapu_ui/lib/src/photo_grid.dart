import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'frame.dart';

/// How many photos sit side by side in a window this wide.
int photoColumns(double windowWidth, {required bool small}) {
  if (windowWidth <= 700) return small ? 4 : 3;
  if (windowWidth <= 1100) return small ? 7 : 5;
  // What the side bar and margins leave. Photos stop growing at the
  // size their thumbnails still look sharp in.
  final room = windowWidth - 278;
  return small ? max(8, (room / 140).ceil()) : max(6, (room / 190).ceil());
}

/// The space between photos.
double photoGap(BuildContext context) =>
    FrameSize.of(context) == FrameSize.phone ? 3 : 5;

/// The space around photos. None on a phone, where they reach the edges;
/// elsewhere they line up with the headings.
EdgeInsets? photoPadding(BuildContext context) =>
    FrameSize.of(context) == FrameSize.phone
    ? null
    : const EdgeInsets.fromLTRB(photoMargin, 0, photoMargin, photoMargin);

/// Beside photos in wider windows, and beside headings everywhere.
const photoMargin = 16.0;

/// Lays out square photos in as many columns as the window has room for.
SliverGridDelegateWithFixedCrossAxisCount photoGrid(
  BuildContext context, {
  required bool small,
}) {
  final gap = photoGap(context);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: photoColumns(
      MediaQuery.sizeOf(context).width,
      small: small,
    ),
    mainAxisSpacing: gap,
    crossAxisSpacing: gap,
  );
}
