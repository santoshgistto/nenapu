import 'package:pocketbase/pocketbase.dart';

/// An account as an admin of its server sees it.
class ServerAccount {
  const ServerAccount({
    required this.id,
    required this.name,
    required this.email,
    required this.admin,
    required this.disabled,
    required this.photos,
    required this.bytes,
  });

  factory ServerAccount.fromJson(Map<String, dynamic> json) => ServerAccount(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    email: json['email'] as String? ?? '',
    admin: json['admin'] == true,
    disabled: json['disabled'] == true,
    photos: (json['photos'] as num? ?? 0).toInt(),
    bytes: (json['bytes'] as num? ?? 0).toInt(),
  );

  final String id;

  /// Empty when none was ever given.
  final String name;
  final String email;
  final bool admin;
  final bool disabled;
  final int photos;

  /// Room their originals and previews take on the server.
  final int bytes;

  String get label => name.isEmpty ? email : name;
}

/// Why the server refused to change an account.
enum AccountFailure implements Exception {
  notAdmin,
  ownAccount,
  notTurnedOff,
  emailDoesNotMatch,
  emailInUse,
  invalid,
  gone,
  unreachable,
  failed;

  factory AccountFailure.from(ClientException e) =>
      switch (e.response['code']) {
        'own_account' => ownAccount,
        'not_turned_off' => notTurnedOff,
        'email_does_not_match' => emailDoesNotMatch,
        'email_in_use' => emailInUse,
        'invalid' => invalid,
        'not_found' => gone,
        _ => switch (e.statusCode) {
          0 => unreachable,
          403 => notAdmin,
          _ => failed,
        },
      };

  String get message => switch (this) {
    notAdmin => 'Only an admin can manage accounts.',
    ownAccount => "You can't do that to your own account.",
    notTurnedOff => 'Turn the account off first.',
    emailDoesNotMatch => "That isn't the account's email.",
    emailInUse => 'Another account has this email.',
    invalid => 'The server did not accept that. Check what you typed.',
    gone => 'That account no longer exists.',
    unreachable => "Can't reach the server.",
    failed => 'Something went wrong. Try again.',
  };
}

/// A size such as "84.2 GB", in units of 1000 as phones and disks do.
String formatBytes(int bytes) {
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1000;
  var unit = 0;
  // 999.95 would round to 1000 of the smaller unit.
  while (value >= 999.95 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  if (unit == 0) return '${value.ceil()} KB';
  final text = value.toStringAsFixed(1);
  return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text} '
      '${units[unit]}';
}
