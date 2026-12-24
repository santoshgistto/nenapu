import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/nenapu_client.dart';
import '../backup/backup_screen.dart' show withThousands;
import '../favorites/favorite_marks.dart';
import 'asset.dart';
import 'asset_picture.dart';
import 'asset_repository.dart';

/// How many photos and videos one month or year holds.
class PhotoYear {
  const PhotoYear({
    required this.year,
    required this.count,
    required this.cover,
  });

  final int year;
  final int count;

  /// The newest of them.
  final Asset cover;
}

/// Adds up [months], which are newest first, by year.
List<PhotoYear> byYear(List<PhotoMonth> months) {
  final years = <PhotoYear>[];
  for (final month in months) {
    final last = years.lastOrNull;
    if (last?.year == month.year) {
      years.last = PhotoYear(
        year: month.year,
        count: last!.count + month.count,
        cover: last.cover,
      );
    } else {
      years.add(
        PhotoYear(year: month.year, count: month.count, cover: month.cover),
      );
    }
  }
  return years;
}

/// Newest first. Asked again each time Years is opened.
final photoYearsProvider = FutureProvider.autoDispose<List<PhotoYear>>(
  (ref) async => byYear(await ref.watch(assetRepositoryProvider).months()),
  retry: (_, _) => null,
);

/// Whether the server can count by year. It learned to together with
/// favorites, and those show in every photo it sends.
final yearsOfferedProvider = favoritesOfferedProvider;

/// Every year as a card.
class YearsGrid extends ConsumerWidget {
  const YearsGrid({super.key, required this.client, required this.onOpen});

  final NenapuClient client;

  /// Called with the year, and whether it is the newest there is.
  final void Function(int year, {required bool newest}) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      switch (ref.watch(photoYearsProvider)) {
        AsyncData(value: final years) => GridView.builder(
          primary: true,
          padding: const EdgeInsets.all(16),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 270,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
          ),
          itemCount: years.length,
          itemBuilder: (context, index) {
            final PhotoYear(:year, :count, :cover) = years[index];
            return AlbumCard(
              name: '$year',
              detail: count == 1 ? '1 item' : '${withThousands(count)} items',
              picture: AssetPicture(client: client, asset: cover),
              onTap: () => onOpen(year, newest: index == 0),
            );
          },
        ),
        AsyncError() => MessagePage(
          message: Message(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load your years",
            body: 'Check your connection and that your server is on.',
            action: FilledButton(
              onPressed: () => ref.invalidate(photoYearsProvider),
              child: const Text('Try again'),
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      };
}
