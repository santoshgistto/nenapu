import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_page.dart';
import '../backup/backup_screen.dart' show withThousands;
import '../settings/account.dart';
import '../settings/account_badge.dart';
import '../settings/settings_frame.dart';
import 'accounts_repository.dart';
import 'copy_text.dart';
import 'form_dialog.dart';
import 'server_account.dart';

enum _Action {
  resetPassword('Reset password', Icons.key_outlined),
  makeAdmin('Make admin', Icons.add_moderator_outlined),
  stopAdmin('Stop being admin', Icons.remove_moderator_outlined),
  turnOn('Turn on', Icons.toggle_on_outlined),
  turnOff('Turn off', Icons.toggle_off_outlined),
  remove('Remove', Icons.delete_outline);

  const _Action(this.label, this.icon);

  final String label;
  final IconData icon;

  /// What can be done to [account].
  static List<_Action> on(ServerAccount account) => [
    resetPassword,
    account.admin ? stopAdmin : makeAdmin,
    if (account.disabled) ...[turnOn, remove] else turnOff,
  ];

  /// Null for the usual colour.
  Color? color(BuildContext context) =>
      this == remove ? Theme.of(context).colorScheme.error : null;
}

/// Who may use this server, for its admins.
class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  AccountsRepository get _accounts => ref.read(accountsRepositoryProvider);

  void _reload() => ref.invalidate(serverAccountsProvider);

  /// Runs [change] and returns what to tell the user if it fails.
  Future<String?> _try(Future<void> Function() change) async {
    try {
      await change();
      return null;
    } on AccountFailure catch (failure) {
      return failure.message;
    } on Unauthorized {
      // The router is already leaving.
      return null;
    } on Object {
      return AccountFailure.failed.message;
    }
  }

  Future<void> _change(Future<void> Function() change) async {
    final error = await _try(change);
    if (!mounted) return;
    _reload();
    if (error != null) showNotice(context, error);
  }

  Future<void> _rename(String current) async {
    final name = TextEditingController(text: current);
    final saved = await showFormDialog(
      context,
      FormDialog(
        title: 'Rename the server',
        fields: [
          TextFormField(
            controller: name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Server name'),
            textCapitalization: TextCapitalization.sentences,
            validator: notBlank('Give your server a name.'),
          ),
        ],
        action: 'Save',
        onSubmit: () => _try(() => _accounts.renameServer(name.text)),
      ),
    );
    if (saved && mounted) _reload();
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final email = TextEditingController();
    String? password;
    final added = await showFormDialog(
      context,
      FormDialog(
        title: 'Add someone',
        text:
            'They get their own private photos. Nobody sees them in Nenapu, '
            'but whoever runs the server machine can read the files on it.',
        fields: [
          TextFormField(
            controller: name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name'),
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            validator: notBlank('Enter their name.'),
          ),
          TextFormField(
            controller: email,
            decoration: const InputDecoration(labelText: 'Email'),
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            validator: notBlank('Enter their email.'),
          ),
        ],
        action: 'Add account',
        onSubmit: () => _try(() async {
          password = await _accounts.add(name: name.text, email: email.text);
        }),
      ),
    );
    if (!added || !mounted) return;
    _reload();
    if (password case final password?) {
      await _showPassword(name.text.trim(), password);
    }
  }

  Future<void> _showPassword(String name, String password) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PasswordDialog(name: name, password: password),
  );

  Future<void> _choose(ServerAccount account) async {
    final action = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _ActionSheet(account: account),
    );
    if (action != null && mounted) await _do(action, account);
  }

  Future<void> _do(_Action action, ServerAccount account) async {
    final name = account.label;
    switch (action) {
      case _Action.makeAdmin:
        if (await askToConfirm(
          context,
          message:
              '$name will be able to add, turn off and remove accounts. '
              "Admins don't see other people's photos.",
          confirm: 'Make admin',
        )) {
          await _change(() => _accounts.setAdmin(account.id, true));
        }
      case _Action.stopAdmin:
        await _change(() => _accounts.setAdmin(account.id, false));
      case _Action.turnOn:
        await _change(() => _accounts.setDisabled(account.id, false));
      case _Action.turnOff:
        if (await askToConfirm(
          context,
          message:
              '$name will be signed out everywhere and backup stops. '
              'Their photos stay. You can turn the account on again.',
          confirm: 'Turn off',
        )) {
          await _change(() => _accounts.setDisabled(account.id, true));
        }
      case _Action.resetPassword:
        if (await askToConfirm(
          context,
          message:
              '$name will be signed out everywhere and gets a temporary '
              'password from you.',
          confirm: 'Reset password',
        )) {
          String? password;
          await _change(() async {
            password = await _accounts.resetPassword(account.id);
          });
          if (password case final password? when mounted) {
            await _showPassword(name, password);
          }
        }
      case _Action.remove:
        await _remove(account);
    }
  }

  Future<void> _remove(ServerAccount account) async {
    final email = TextEditingController();
    final matches = ValueNotifier(false);
    email.addListener(
      () => matches.value =
          email.text.trim().toLowerCase() == account.email.toLowerCase(),
    );
    final count = account.photos == 1
        ? '1 photo or video'
        : '${withThousands(account.photos)} photos and videos';
    final removed = await showFormDialog(
      context,
      FormDialog(
        title: 'Remove ${account.label}?',
        text:
            'This deletes the account and its $count '
            '(${formatBytes(account.bytes)}) from the server for good. '
            'With many photos it can take some minutes.\n\n'
            'Type the email of the account to go on.',
        fields: [
          TextFormField(
            controller: email,
            decoration: InputDecoration(labelText: account.email),
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
          ),
        ],
        action: 'Remove',
        ready: matches,
        onSubmit: () =>
            _try(() => _accounts.remove(account.id, email: email.text)),
      ),
    );
    if (!mounted) return;
    _reload();
    if (removed) showNotice(context, '${account.label} has been removed');
  }

  @override
  Widget build(BuildContext context) {
    final admin = ref.watch(accountProvider).admin;
    final loaded = admin ? ref.watch(serverAccountsProvider) : null;
    final ownId = switch (ref.watch(authControllerProvider)) {
      SignedIn(:final userId) => userId,
      _ => '',
    };
    final wide = SettingsFrame.isWide(context);
    return SettingsFrame(
      section: SettingsSection.accounts,
      actions: [
        if (loaded?.hasValue ?? false)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.tonalIcon(
              onPressed: _add,
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Add'),
            ),
          ),
      ],
      body: switch (loaded) {
        null => MessagePage(
          message: Message(
            icon: Icons.lock_outline,
            title: AccountFailure.notAdmin.message,
          ),
        ),
        // Stays on screen while it is read again.
        AsyncValue(:final value?) => PageColumn(
          children: [
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(value.serverName),
              subtitle: const Text('Server name'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _rename(value.serverName),
            ),
            if (value case (
              :final free?,
              :final size?,
              serverName: _,
              accounts: _,
            ))
              ListTile(
                leading: const Icon(Icons.storage_outlined),
                title: Text('${formatBytes(free)} free'),
                subtitle: Text(
                  free < 10000000000
                      ? 'Of ${formatBytes(size)}. Make room soon: backup '
                            'stops when the disk is full.'
                      : 'Of ${formatBytes(size)} on the server',
                ),
              ),
            const Divider(height: 24),
            for (final account in value.accounts)
              _AccountTile(
                account: account,
                own: account.id == ownId,
                wide: wide,
                // On a phone all the actions are in a sheet.
                onTap: wide || account.id == ownId
                    ? null
                    : () => _choose(account),
                onAction: (action) => _do(action, account),
              ),
          ],
        ),
        AsyncError(:final error) => MessagePage(
          message: Message(
            icon: Icons.cloud_off_outlined,
            title: error == AccountFailure.notAdmin
                ? AccountFailure.notAdmin.message
                : "Couldn't load the accounts",
            body: 'Check your connection and that your server is on.',
            action: FilledButton(
              onPressed: _reload,
              child: const Text('Try again'),
            ),
          ),
        ),
        _ => const NapiLoading(),
      },
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({
    required this.account,
    required this.own,
    required this.wide,
    required this.onTap,
    required this.onAction,
  });

  final ServerAccount account;
  final bool own;

  /// Whether the actions are in a menu at the end of the row.
  final bool wide;
  final ValueChanged<_Action> onAction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return ListTile(
      leading: Opacity(
        opacity: account.disabled ? 0.5 : 1,
        child: AccountBadge(
          account: Account(name: account.name, email: account.email),
          size: 40,
        ),
      ),
      title: Text(own ? '${account.label} (you)' : account.label),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (account.name.isNotEmpty) Text(account.email),
          if (account.admin) const Text('Admin'),
          if (account.disabled)
            Text(
              'Turned off',
              style: TextStyle(color: theme.colorScheme.error),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatBytes(account.bytes),
            style: theme.textTheme.bodyMedium?.copyWith(color: quiet),
          ),
          if (wide) ...[
            const SizedBox(width: 8),
            // Nothing can be done to oneself here; the sizes still line up.
            own
                ? const Visibility.maintain(
                    visible: false,
                    child: IconButton(
                      onPressed: null,
                      icon: Icon(Icons.more_vert),
                    ),
                  )
                : _ActionMenu(account: account, onAction: onAction),
          ],
        ],
      ),
      onTap: onTap,
    );
  }
}

class _ActionMenu extends StatelessWidget {
  const _ActionMenu({required this.account, required this.onAction});

  final ServerAccount account;
  final ValueChanged<_Action> onAction;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final action in _Action.on(account))
        MenuItemButton(
          leadingIcon: Icon(action.icon, color: action.color(context)),
          onPressed: () => onAction(action),
          child: Text(
            action.label,
            style: TextStyle(color: action.color(context)),
          ),
        ),
    ],
    builder: (context, menu, _) => IconButton(
      tooltip: 'Actions for ${account.label}',
      icon: const Icon(Icons.more_vert),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}

class _ActionSheet extends StatelessWidget {
  const _ActionSheet({required this.account});

  final ServerAccount account;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              account.email,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final action in _Action.on(account))
            ListTile(
              leading: Icon(action.icon, color: action.color(context)),
              title: Text(
                action.label,
                style: TextStyle(color: action.color(context)),
              ),
              onTap: () => Navigator.of(context).pop(action),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// Shows a temporary password, the only time it can be seen.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.name, required this.password});

  final String name;
  final String password;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  /// Null until Copy is pressed.
  bool? _copied;

  Future<void> _copy() async {
    final copied = await copyText(widget.password);
    if (mounted) setState(() => _copied = copied);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Temporary password'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          widget.password,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        Text(
          'Give it to ${widget.name}. Nenapu asks them to choose their own '
          'when they sign in. It is not shown again.',
        ),
        if (_copied == false) ...[
          const SizedBox(height: 12),
          Text(
            "Couldn't copy it here. Write it down instead.",
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    ),
    actions: [
      TextButton.icon(
        onPressed: _copy,
        icon: Icon(_copied ?? false ? Icons.check : Icons.copy_outlined),
        label: Text(_copied ?? false ? 'Copied' : 'Copy'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Done'),
      ),
    ],
  );
}
