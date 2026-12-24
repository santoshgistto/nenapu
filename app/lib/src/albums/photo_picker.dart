import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../auth/auth_controller.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';
import '../library/timeline.dart';
import '../library/timeline_controller.dart';

/// Lets the user tick photos from the library. Pops with the chosen
/// asset ids, or null if cancelled. Photos in [alreadyIn] are shown as
/// taken and cannot be chosen.
class PhotoPicker extends ConsumerStatefulWidget {
  const PhotoPicker({super.key, required this.alreadyIn});

  final Set<String> alreadyIn;

  @override
  ConsumerState<PhotoPicker> createState() => _PhotoPickerState();
}

class _PhotoPickerState extends ConsumerState<PhotoPicker> {
  final _chosen = <String>{};

  @override
  Widget build(BuildContext context) {
    final timeline = ref.watch(timelineControllerProvider);
    final client = ref.watch(nenapuClientProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Add photos'),
        actions: [
          TextButton(
            onPressed: _chosen.isEmpty
                ? null
                : () => Navigator.of(context).pop(_chosen.toList()),
            child: Text(_chosen.isEmpty ? 'Add' : 'Add ${_chosen.length}'),
          ),
        ],
      ),
      body: switch (timeline) {
        AsyncData(:final value) when client != null =>
          value.assets.isEmpty
              ? const MessagePage(
                  message: Message(title: 'No photos in your library yet.'),
                )
              : NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    final metrics = notification.metrics;
                    if (metrics.extentAfter < metrics.viewportDimension * 2) {
                      ref.read(timelineControllerProvider.notifier).loadMore();
                    }
                    return false;
                  },
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 2,
                          crossAxisSpacing: 2,
                        ),
                    itemCount: value.assets.length,
                    itemBuilder: (context, index) {
                      final asset = value.assets[index];
                      final taken = widget.alreadyIn.contains(asset.id);
                      final chosen = _chosen.contains(asset.id);
                      return PhotoTile(
                        key: ValueKey('pick-${asset.id}'),
                        picture: AssetPicture(client: client, asset: asset),
                        videoLength: asset.kind == AssetKind.video
                            ? formatDuration(asset.duration)
                            : null,
                        chosen: chosen,
                        note: taken ? 'In album' : null,
                        onTap: taken
                            ? null
                            : () => setState(
                                () => chosen
                                    ? _chosen.remove(asset.id)
                                    : _chosen.add(asset.id),
                              ),
                      );
                    },
                  ),
                ),
        AsyncError() => const MessagePage(
          message: Message(title: "Couldn't load your photos."),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
