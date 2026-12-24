import 'package:material_ui/material_ui.dart';

import 'account.dart';

/// A round badge with the account's initial.
class AccountBadge extends StatelessWidget {
  const AccountBadge({super.key, required this.account, this.size = 36});

  final Account account;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final initial = account.initial;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          shape: BoxShape.circle,
        ),
        child: initial == null
            ? Icon(
                Icons.person_outline,
                size: size * 0.6,
                color: colors.onSecondaryContainer,
              )
            : Text(
                initial,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  color: colors.onSecondaryContainer,
                  fontSize: size * 0.44,
                  fontWeight: FontWeight.w700,
                ),
              ),
      ),
    );
  }
}
