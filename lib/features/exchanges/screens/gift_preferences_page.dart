import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../models/exchange_participation.dart';
import '../repositories/exchange_participation_repository.dart';

class GiftPreferencesPage extends StatefulWidget {
  const GiftPreferencesPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    required this.person,
    required this.editable,
    super.key,
  });

  final ExchangeParticipationRepository repository;
  final String groupId;
  final String exchangeId;
  final ExchangeParticipant person;
  final bool editable;

  @override
  State<GiftPreferencesPage> createState() => _GiftPreferencesPageState();
}

class _GiftPreferencesPageState extends State<GiftPreferencesPage>
    with WorkspaceAction<GiftPreferencesPage> {
  final _likes = TextEditingController();
  final _preferences = TextEditingController();
  final _ideas = TextEditingController();
  late Future<void> _data = _load();

  Future<void> _load() async {
    final value = await widget.repository.loadPreferences(
      widget.groupId,
      widget.exchangeId,
      widget.person.id,
    );
    if (!mounted) return;
    _likes.text = value.likes;
    _preferences.text = value.preferences;
    _ideas.text = value.ideas;
  }

  void _reload() {
    final next = _load();
    setState(() {
      _data = next;
    });
  }

  Future<void> _save() => act(() async {
    await widget.repository.savePreferences(
      widget.groupId,
      widget.exchangeId,
      widget.person.id,
      GiftPreferences(
        likes: _likes.text,
        preferences: _preferences.text,
        ideas: _ideas.text,
      ),
    );
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
    }
  });

  Widget _field(String label, TextEditingController controller) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      readOnly: !widget.editable || busy,
      minLines: 2,
      maxLines: 4,
      maxLength: GiftPreferences.maxLength,
      decoration: workspaceField(label),
    ),
  );

  @override
  void dispose() {
    _likes.dispose();
    _preferences.dispose();
    _ideas.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _data,
    builder: (context, snapshot) => PopScope(
      canPop: !busy,
      child: WorkspacePage(
        title: 'Gustos y preferencias',
        wrapTitle: true,
        maxWidth: 540,
        children: [
          WorkspaceHeading(widget.person.displayName),
          const Text(
            'Estas notas son privadas. Puedes dejar cualquier campo vacío.',
          ),
          const SizedBox(height: 16),
          if (snapshot.connectionState != ConnectionState.done)
            const WorkspaceNotice(busy: true)
          else if (snapshot.hasError)
            WorkspaceNotice(
              message: workspaceMessage(snapshot.error!),
              onRetry: _reload,
            )
          else ...[
            _field('Gustos', _likes),
            _field('Preferencias', _preferences),
            _field('Ideas de regalos', _ideas),
            WorkspaceNotice(message: failure, busy: busy),
            if (widget.editable)
              FilledButton(
                onPressed: busy ? null : _save,
                child: const Text('Guardar preferencias'),
              ),
          ],
        ],
      ),
    ),
  );
}
