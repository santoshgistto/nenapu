import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// Plays a video from [url], starting at once. Tap to pause or resume.
class NetworkVideo extends StatefulWidget {
  const NetworkVideo({super.key, required this.url});

  final Uri url;

  @override
  State<NetworkVideo> createState() => _NetworkVideoState();
}

class _NetworkVideoState extends State<NetworkVideo> {
  late final VideoPlayerController _controller;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(widget.url)
      ..addListener(_onChanged);
    _start();
  }

  Future<void> _start() async {
    try {
      await _controller.initialize();
      await _controller.play();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return const Center(
        child: Text(
          "This video can't be played here.",
          style: TextStyle(color: Colors.white),
        ),
      );
    }
    final value = _controller.value;
    if (!value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return GestureDetector(
      onTap: () => value.isPlaying ? _controller.pause() : _controller.play(),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: value.aspectRatio,
              child: VideoPlayer(_controller),
            ),
          ),
          if (!value.isPlaying)
            const Icon(Icons.play_arrow, size: 72, color: Colors.white),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: SafeArea(
              child: VideoProgressIndicator(_controller, allowScrubbing: true),
            ),
          ),
        ],
      ),
    );
  }
}
