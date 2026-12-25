import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// How much room the window gives. The width decides, not which way
/// round the window is.
enum FrameSize {
  /// Up to 700: a bottom bar.
  phone,

  /// Up to 1100: a narrow side bar.
  medium,

  /// Beyond: a side bar.
  wide;

  static FrameSize of(BuildContext context) =>
      switch (MediaQuery.sizeOf(context).width) {
        <= 700 => phone,
        <= 1100 => medium,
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

  final List<FrameItem> items;

  /// Null when what is shown belongs to none of [items]. A phone has
  /// no frame around such a page.
  final int? selected;
  final ValueChanged<int> onSelected;

  /// The full logo, and the small one for the narrow side bar.
  final Widget logo;
  final Widget mark;

  final String searchHint;

  /// Opens search. Null where search cannot run, which hides the bar.
  final VoidCallback? onSearch;

  /// Small buttons at the top right. In a side bar, at the bottom of it
  /// where there is no search.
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
                corner: widget.showHeader ? 22 : 0,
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
        selectedIndex: widget.selected ?? 0,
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
    // Without search nothing needs a strip above the panel.
    final strip = widget.onSearch != null;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: wide ? 228 : 100,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: wide ? 16 : 8,
                        vertical: 20,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(left: wide ? 10 : 0),
                            child: Align(
                              alignment: wide
                                  ? AlignmentDirectional.centerStart
                                  : Alignment.center,
                              child: wide ? widget.logo : widget.mark,
                            ),
                          ),
                          const SizedBox(height: 28),
                          for (final (index, item) in widget.items.indexed)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: _SideItem(
                                item: item,
                                selected: index == widget.selected,
                                wide: wide,
                                onTap: () => widget.onSelected(index),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (!strip)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: wide ? 16 : 8,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: widget.actions,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  if (!strip)
                    const SizedBox(height: 12)
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 12, 18, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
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

/// Looks like a field, but opens the search screen.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.hint, required this.onTap});

  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  Icon(Icons.search, color: quiet),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(color: quiet),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({
    required this.item,
    required this.selected,
    required this.wide,
    required this.onTap,
  });

  final FrameItem item;
  final bool selected;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = selected ? colors.onSecondaryContainer : colors.onSurface;
    final icon = Icon(selected ? item.selectedIcon : item.icon, color: color);
    final label = Text(
      item.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (wide ? theme.textTheme.bodyLarge : theme.textTheme.labelMedium)
          ?.copyWith(
            color: color,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? colors.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(wide ? 30 : 18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 18 : 4,
                  vertical: wide ? 4 : 10,
                ),
                child: wide
                    ? Row(
                        children: [
                          icon,
                          const SizedBox(width: 16),
                          Expanded(child: label),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [icon, const SizedBox(height: 4), label],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
