import 'package:material_ui/material_ui.dart';

import 'asset.dart';

/// The photos ticked in one grid. Choosing goes on for as long as at
/// least one is.
class Selection extends ChangeNotifier {
  final _ids = <String>{};

  bool get isActive => _ids.isNotEmpty;
  int get count => _ids.length;

  bool contains(String id) => _ids.contains(id);

  void toggle(String id) {
    if (!_ids.remove(id)) _ids.add(id);
    notifyListeners();
  }

  void clear() {
    if (_ids.isEmpty) return;
    _ids.clear();
    notifyListeners();
  }

  /// Forgets photos that are no longer among [assets]. Quiet, because it
  /// is called while the grid is being built.
  void keepOnly(Iterable<Asset> assets) {
    if (_ids.isEmpty) return;
    _ids.retainAll({for (final asset in assets) asset.id});
  }

  /// The ticked ones, in the order of [assets].
  List<String> idsIn(Iterable<Asset> assets) => [
    for (final asset in assets)
      if (_ids.contains(asset.id)) asset.id,
  ];
}

/// Takes the place of a screen's bar while photos are being chosen.
class SelectionBar extends StatelessWidget implements PreferredSizeWidget {
  const SelectionBar({
    super.key,
    required this.selection,
    required this.actions,
  });

  final Selection selection;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    leading: IconButton(
      tooltip: 'Stop selecting',
      icon: const Icon(Icons.close),
      onPressed: selection.clear,
    ),
    title: Text('${selection.count} selected'),
    actions: actions,
  );
}

/// Makes Back stop choosing before it leaves the screen.
class SelectionScope extends StatelessWidget {
  const SelectionScope({
    super.key,
    required this.selection,
    required this.child,
  });

  final Selection selection;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !selection.isActive,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) selection.clear();
    },
    child: child,
  );
}
