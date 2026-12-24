import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// How much room the window gives. The width decides, not which way
/// round the window is. The widths are Material 3's.
enum FrameSize {
  /// Below 600: a bottom bar.
  phone,

  /// Below 1200: a rail at the side.
  medium,

  /// Beyond: a drawer that stays open.
  wide;

  static FrameSize of(BuildContext context) =>
      switch (MediaQuery.sizeOf(context).width) {
        < 600 => phone,
        < 1200 => medium,
        _ => wide,
      };
}

/// One section of the app in the [NenapuFrame].
class FrameItem {
  const FrameItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// What stays around every section: navigation, search and the actions
/// at the top, with the section itself on a rounded panel.
class NenapuFrame extends StatefulWidget {
  const NenapuFrame({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.logo,
    required this.mark,
    required this.searchHint,
    this.onSearch,
    this.actions = const [],
    this.showHeader = true,
    required this.child,
  });

  /// How wide the drawer of wide windows is.
  static const drawerWidth = 256.0;

  final List<FrameItem> items;
  final int selected;
  final ValueChanged<int> onSelected;

  /// The full logo, and the small one for the rail.
  final Widget logo;
  final Widget mark;

  final String searchHint;

  /// Opens search. Null where search cannot run, which hides the bar.
  final VoidCallback? onSearch;

  /// Small buttons at the top right.
  final List<Widget> actions;

  /// Whether a phone shows the header. A page inside a section has its
  /// own bar with a way back. Wider windows always have room for it.
  final bool showHeader;

  final Widget child;

  @override
  State<NenapuFrame> createState() => _NenapuFrameState();
}

class _NenapuFrameState extends State<NenapuFrame> {
  /// On a phone, the logo makes room while the user scrolls down.
  bool _logoAway = false;

  @override
  void didUpdateWidget(NenapuFrame old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _logoAway = false;
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    var away = _logoAway;
    if (notification is UserScrollNotification) {
      switch (notification.direction) {
        case ScrollDirection.reverse:
          // Not near the end, where the extra room would itself move
          // the list.
          if (metrics.extentAfter > 200) away = true;
        case ScrollDirection.forward:
          away = false;
        case ScrollDirection.idle:
      }
    } else if (notification is ScrollEndNotification && metrics.pixels <= 0) {
      away = false;
    }
    if (away != _logoAway) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _logoAway = away);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => switch (FrameSize.of(context)) {
    FrameSize.phone => _phone(context),
    final size => _withSideBar(context, wide: size == FrameSize.wide),
  };

  Widget _phone(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (widget.showHeader) ...[
              ClipRect(
                child: AnimatedAlign(
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  alignment: Alignment.bottomCenter,
                  heightFactor: _logoAway ? 0 : 1,
                  child: ExcludeFocus(
                    excluding: _logoAway,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: widget.logo,
                            ),
                          ),
                          ...widget.actions,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.onSearch != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                  child: _SearchBar(
                    hint: widget.searchHint,
                    onTap: widget.onSearch!,
                  ),
                ),
            ],
            Expanded(
              child: _Panel(
                corner: widget.showHeader ? NenapuCorners.panel : 0,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: widget.child,
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.selected,
        onDestinationSelected: widget.onSelected,
        destinations: [
          for (final item in widget.items)
            NavigationDestination(
              icon: Icon(item.icon),
              selectedIcon: Icon(item.selectedIcon),
              label: item.label,
            ),
        ],
      ),
    );
  }

  Widget _withSideBar(BuildContext context, {required bool wide}) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            wide ? _drawer() : _rail(),
            Expanded(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 12, 18, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: widget.onSearch == null
                              ? const SizedBox(height: 48)
                              : Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 640,
                                    ),
                                    child: _SearchBar(
                                      hint: widget.searchHint,
                                      onTap: widget.onSearch!,
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(width: 12),
                        ...widget.actions,
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 18),
                      child: _Panel(
                        corner: NenapuCorners.panel,
                        child: widget.child,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rail() => NavigationRail(
    labelType: NavigationRailLabelType.all,
    scrollable: true,
    leading: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: widget.mark,
    ),
    selectedIndex: widget.selected,
    onDestinationSelected: widget.onSelected,
    destinations: [
      for (final item in widget.items)
        NavigationRailDestination(
          icon: Icon(item.icon),
          selectedIcon: Icon(item.selectedIcon),
          label: Text(item.label),
        ),
    ],
  );

  Widget _drawer() => SizedBox(
    width: NenapuFrame.drawerWidth,
    child: NavigationDrawer(
      selectedIndex: widget.selected,
      onDestinationSelected: widget.onSelected,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 20, 16, 20),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: widget.logo,
          ),
        ),
        for (final item in widget.items)
          NavigationDrawerDestination(
            icon: Icon(item.icon),
            selectedIcon: Icon(item.selectedIcon),
            // The drawer does not shorten names; very large text needs it.
            label: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: NenapuFrame.drawerWidth - 24 - 16 - 24 - 12 - 12,
              ),
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
    ),
  );
}

/// Holds the section. Screens on it take its colour for their own
/// background.
class _Panel extends StatelessWidget {
  const _Panel({required this.corner, required this.child});

  final double corner;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.surface;
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(corner)),
      child: ColoredBox(
        color: color,
        child: Theme(
          data: theme.copyWith(
            scaffoldBackgroundColor: color,
            appBarTheme: theme.appBarTheme.copyWith(backgroundColor: color),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Opens the search screen. Looks like Material's search bar, but is a
/// button: nothing can be typed until the screen is open.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.hint, required this.onTap});

  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: hint,
    child: Stack(
      children: [
        ExcludeSemantics(
          child: ExcludeFocus(
            child: IgnorePointer(
              child: SearchBar(
                hintText: hint,
                leading: const Icon(Icons.search),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(customBorder: const StadiumBorder(), onTap: onTap),
          ),
        ),
      ],
    ),
  );
}
