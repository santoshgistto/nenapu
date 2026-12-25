import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../indexing/index_card.dart';
import '../people/people_card.dart';
import 'settings_frame.dart';

/// The search index and grouping people, on a page of its own beside the others.
class SearchSettingsScreen extends StatelessWidget {
  const SearchSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const SettingsFrame(
    section: SettingsSection.search,
    body: PageColumn(children: [IndexCard(), PeopleCard()]),
  );
}
