import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../accounts/form_dialog.dart';
import '../api/server_url.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_page.dart';
import 'account.dart';

const _failed = "Couldn't save. Try again.";

/// Lets anyone change their own name.
Future<void> changeOwnName(BuildContext context, WidgetRef ref) async {
  final name = TextEditingController(text: ref.read(accountProvider).name);
  await showFormDialog(
    context,
    FormDialog(
      title: 'Your name',
      fields: [
        TextFormField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Your name'),
          textCapitalization: TextCapitalization.words,
          validator: notBlank('Enter your name.'),
        ),
      ],
      action: 'Save',
      onSubmit: () async {
        try {
          await ref.read(authControllerProvider.notifier).rename(name.text);
          return null;
        } on Object {
          return _failed;
        }
      },
    ),
  );
}

/// Lets anyone change their own password.
Future<void> changeOwnPassword(BuildContext context, WidgetRef ref) async {
  final current = TextEditingController();
  final chosen = TextEditingController();
  final changed = await showFormDialog(
    context,
    FormDialog(
      title: 'Change password',
      text: 'Your other devices will have to sign in again.',
      fields: [
        TextFormField(
          controller: current,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Current password'),
          obscureText: true,
          textInputAction: TextInputAction.next,
          validator: notBlank('Enter your current password.'),
        ),
        TextFormField(
          controller: chosen,
          decoration: newPasswordDecoration('New password'),
          obscureText: true,
          validator: checkNewPassword,
        ),
      ],
      action: 'Save',
      onSubmit: () async {
        try {
          await ref
              .read(authControllerProvider.notifier)
              .changePassword(current: current.text, chosen: chosen.text);
          return null;
        } on WrongPassword {
          return "The current password isn't right.";
        } on ServerCheckFailure catch (failure) {
          return describeServerFailure(failure);
        } on Object {
          return _failed;
        }
      },
    ),
  );
  if (changed && context.mounted) showNotice(context, 'Password changed');
}
