import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../library/asset_picture.dart';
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
    final theme = Theme.of(context);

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
              ? const Center(child: Text('No photos in your library yet.'))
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
                      return GestureDetector(
                        key: ValueKey('pick-${asset.id}'),
                        onTap: taken
                            ? null
                            : () => setState(
                                () => chosen
                                    ? _chosen.remove(asset.id)
                                    : _chosen.add(asset.id),
                              ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Opacity(
                              opacity: taken ? 0.4 : 1,
                              child: AssetPicture(client: client, asset: asset),
                            ),
                            if (taken)
                              Center(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      'In album',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (chosen)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: CircleAvatar(
                                  radius: 12,
                                  backgroundColor: theme.colorScheme.primary,
                                  child: Icon(
                                    Icons.check,
                                    size: 16,
                                    color: theme.colorScheme.onPrimary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
        AsyncError() => const Center(child: Text("Couldn't load your photos.")),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
