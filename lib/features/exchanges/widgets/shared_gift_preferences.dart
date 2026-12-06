import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../profiles/personal_details.dart';
import '../models/draw_result.dart';
import '../models/exchange_participation.dart';

class SharedGiftPreferences extends StatelessWidget {
  const SharedGiftPreferences(this.details, {super.key});

  final SharedGiftDetails details;

  @override
  Widget build(BuildContext context) {
    final items = <(String, String)>[
      for (final field in GiftField.values)
        if (details.notes?.value(field) case final String value
            when value.trim().isNotEmpty)
          (field.label, value),
      if (details.profile case final profile?)
        for (final field in [
          ProfileField.about,
          ProfileField.hobbies,
          ProfileField.colors,
          ProfileField.clothing,
          ProfileField.pants,
          ProfileField.shoeSize,
          ProfileField.age,
        ])
          if (profile.text(field) case final value when value.trim().isNotEmpty)
            (
              field.label,
              field == ProfileField.shoeSize &&
                      profile.text(ProfileField.shoeSystem).isNotEmpty
                  ? '$value ${profile.text(ProfileField.shoeSystem)}'
                  : value,
            ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (items.isEmpty)
          const Text('Todavía no ha compartido sus preferencias'),
        for (final (index, item) in items.indexed) ...[
          if (index > 0) const Divider(height: TocoSpace.xl),
          Text(item.$1, style: Theme.of(context).textTheme.titleSmall),
          Text(item.$2),
        ],
      ],
    );
  }
}
