import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/personal_profiles_repository.dart';
import '../models/exchange_participation.dart';
import '../repositories/exchange_participation_repository.dart';

class GiftPreferencesPage extends StatefulWidget {
  const GiftPreferencesPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    required this.person,
    required this.editable,
    this.personalProfiles,
    super.key,
  });

  final ExchangeParticipationRepository repository;
  final String groupId;
  final String exchangeId;
  final ExchangeParticipant person;
  final bool editable;
  final PersonalProfilesRepository? personalProfiles;

  @override
  State<GiftPreferencesPage> createState() => _GiftPreferencesPageState();
}

class _GiftPreferencesPageState extends State<GiftPreferencesPage>
    with WorkspaceAction<GiftPreferencesPage> {
  final _inputs = {
    for (final field in GiftField.values) field: TextEditingController(),
  };
  final _configured = <GiftField>{};
  final _shared = <GiftField>{};
  late GiftPreferences _original;
  PersonalDetails _general = const PersonalDetails();
  bool _generalUnavailable = false;
  late Future<void> _data = _load();
  bool _dirty = false;
  bool _confirming = false;

  Future<void> _load() async {
    final specific = widget.repository.loadPreferences(
      widget.groupId,
      widget.exchangeId,
      widget.person.id,
    );
    final profile = _loadGeneral();
    _original = await specific;
    _general = await profile;
    if (!mounted) return;
    for (final field in GiftField.values) {
      final value = _original.value(field);
      _inputs[field]!.text = value ?? '';
      if (value != null) _configured.add(field);
    }
    _shared.addAll(_original.shared);
    for (final field in GiftField.values) {
      if (_original.value(field) != null) continue;
      if (field == GiftField.preferences ||
          _general.sharesInEditor(ProfileField.values.byName(field.name))) {
        _shared.add(field);
      }
    }
  }

  Future<PersonalDetails> _loadGeneral() async {
    try {
      final store = widget.personalProfiles;
      if (store == null) return const PersonalDetails();
      final person = widget.person;
      return await store.load(
        person.ownerUid,
        dependentId: person.kind == ExchangeParticipantKind.linked
            ? person.sourceId.split('_').last
            : null,
      );
    } catch (_) {
      _generalUnavailable = true;
      return const PersonalDetails();
    }
  }

  void _reload() => setState(() {
    _generalUnavailable = false;
    _configured.clear();
    _shared.clear();
    _data = _load();
  });

  void _change(VoidCallback update) => setState(() {
    update();
    _dirty = true;
  });

  String? _value(GiftField field) =>
      _configured.contains(field) ? _inputs[field]!.text : null;

  Future<void> _save() => act(() async {
    await widget.repository.savePreferences(
      widget.groupId,
      widget.exchangeId,
      widget.person.id,
      GiftPreferences(
        likes: _value(GiftField.likes),
        preferences: _value(GiftField.preferences),
        ideas: _value(GiftField.ideas),
        wishlist: _value(GiftField.wishlist),
        avoid: _value(GiftField.avoid),
        shared: _shared.intersection(_configured),
        version: _original.version,
      ),
    );
    if (mounted) Navigator.of(context).pop(true);
  });

  Future<void> _discard() async {
    if (!_dirty || busy || _confirming) return;
    _confirming = true;
    final discard = await confirmDiscardChanges(context);
    _confirming = false;
    if (discard && mounted) Navigator.of(context).pop();
  }

  String _sharingSummary(GiftField field) {
    if (_configured.contains(field)) {
      if (_value(field)!.trim().isEmpty) return 'Vacío en este intercambio.';
      return _shared.contains(field)
          ? 'Se comparte con quienes administran el intercambio y con quien te regala tras el sorteo.'
          : 'Privado en este intercambio.';
    }
    if (field == GiftField.preferences) return 'Sin información específica.';
    if (_generalUnavailable) {
      return 'Preferencia general pendiente de consultar.';
    }
    final inherited = ProfileField.values.byName(field.name);
    final value = _general.text(inherited);
    if (value.isEmpty) return 'Sin información general.';
    return _general.shared.contains(inherited)
        ? 'Se comparte desde el perfil: $value'
        : 'El campo general es privado.';
  }

  Widget _field(GiftField field) {
    final configured = _configured.contains(field);
    final showSwitch =
        configured && (widget.editable || _original.shared.contains(field));
    return WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(field.label, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: TocoSpace.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TocoStatusBadge(
              configured
                  ? 'De este intercambio'
                  : field == GiftField.preferences
                  ? 'Sin personalizar'
                  : 'Del perfil general',
            ),
          ),
          const SizedBox(height: TocoSpace.sm),
          if (widget.editable || configured)
            Semantics(
              label: '${field.label} para este intercambio',
              child: TextField(
                key: ValueKey(field),
                controller: _inputs[field],
                readOnly: !widget.editable || busy,
                minLines: 2,
                maxLines: 4,
                maxLength: GiftPreferences.maxLength,
                decoration: const InputDecoration(),
                onChanged: (_) => _change(() => _configured.add(field)),
              ),
            ),
          if (widget.editable)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: configured,
              title: Text('Personalizar ${field.label.toLowerCase()}'),
              onChanged: busy
                  ? null
                  : (enabled) => _change(() {
                      if (enabled == true) {
                        _configured.add(field);
                      } else {
                        _configured.remove(field);
                      }
                    }),
            ),
          if (showSwitch)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Compartir ${field.label.toLowerCase()}'),
              value: _shared.contains(field),
              onChanged: busy
                  ? null
                  : (visible) => _change(() {
                      if (visible) {
                        _shared.add(field);
                      } else {
                        _shared.remove(field);
                      }
                    }),
            ),
          Text(
            _sharingSummary(field),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _data,
    builder: (context, snapshot) => PopScope(
      canPop: !busy && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _discard();
      },
      child: WorkspacePage(
        title: 'Gustos y preferencias',
        wrapTitle: true,
        maxWidth: 600,
        children: [
          WorkspaceCard(
            tint: TocoPalette.ivory,
            child: TocoItemHeading(
              leading: const TocoIconBadge(icon: Icons.favorite_border),
              title: widget.person.displayName,
              subtitle: const Text(
                'Los administradores y, tras el sorteo, quien te regala pueden consultar los campos compartidos. Un campo personalizado vacío no se comparte.',
              ),
            ),
          ),
          if (snapshot.connectionState != ConnectionState.done)
            const WorkspaceNotice(busy: true)
          else if (snapshot.hasError)
            WorkspaceNotice(
              message: workspaceMessage(snapshot.error!),
              onRetry: _reload,
            )
          else ...[
            for (final field in GiftField.values) _field(field),
            if (widget.personalProfiles != null)
              WorkspaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const TocoSectionTitle('Pasatiempos, colores y tallas'),
                    const Text('Se administran desde el perfil general.'),
                    if (_generalUnavailable)
                      const WorkspaceNotice(
                        message: 'No se pudo consultar el perfil general.',
                      ),
                    for (final field in [
                      ProfileField.hobbies,
                      ProfileField.colors,
                      ProfileField.clothing,
                      ProfileField.pants,
                      ProfileField.shoeSize,
                    ])
                      if (_general.text(field).isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: TocoSpace.sm),
                          child: Text(
                            _general.shared.contains(field)
                                ? '${field.label}: ${_general.text(field)} · Compartido'
                                : '${field.label} · Privado',
                          ),
                        ),
                  ],
                ),
              ),
            WorkspaceNotice(message: failure, busy: busy),
            if (widget.editable || _original.shared.isNotEmpty)
              FilledButton(
                onPressed: busy || !_dirty ? null : _save,
                child: const Text('Guardar preferencias'),
              ),
          ],
        ],
      ),
    ),
  );
}
