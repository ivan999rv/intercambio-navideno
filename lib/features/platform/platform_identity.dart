import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import '../profiles/profile_avatar_badge.dart';

class PlatformIdentity extends StatelessWidget {
  const PlatformIdentity({
    required this.name,
    this.email,
    this.status,
    super.key,
  });

  factory PlatformIdentity.fromMap(Map? identity) => PlatformIdentity(
    name: identity?['name'] as String? ?? '',
    email: identity?['email'] as String?,
    status: identity?['status'] as String?,
  );

  final String name;
  final String? email, status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final label = name.trim().isEmpty ? 'Cuenta sin nombre' : name;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProfileAvatarBadge(name: label, size: 40),
        const SizedBox(width: TocoSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.titleMedium),
              if (email case final address? when address.isNotEmpty)
                Text(address, style: theme.bodyMedium)
              else if (status != 'deleted')
                const Text('Correo no disponible'),
              if (status == 'incomplete')
                const Text('Perfil pendiente de completar'),
            ],
          ),
        ),
      ],
    );
  }
}

class PlatformIds extends StatelessWidget {
  const PlatformIds(this.ids, {super.key});

  final Map<String, String> ids;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Datos técnicos'),
    tilePadding: EdgeInsets.zero,
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final entry in ids.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: TocoSpace.sm),
          child: SelectableText('${entry.key} · ${entry.value}'),
        ),
    ],
  );
}

const platformLimitLabels = {
  'groups': 'Grupos como propietario',
  'exchanges': 'Intercambios activos por grupo',
  'participants': 'Participantes por intercambio',
};
