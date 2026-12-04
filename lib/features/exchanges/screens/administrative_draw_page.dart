import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../models/draw_result.dart';
import '../repositories/draw_results_repository.dart';

class AdministrativeDrawPage extends StatefulWidget {
  const AdministrativeDrawPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    super.key,
  });

  final DrawResultsRepository repository;
  final String groupId;
  final String exchangeId;

  @override
  State<AdministrativeDrawPage> createState() => _AdministrativeDrawPageState();
}

class _AdministrativeDrawPageState extends State<AdministrativeDrawPage>
    with WorkspaceAction<AdministrativeDrawPage> {
  late Future<List<DrawGiver>> _givers = _load();
  bool _confirming = false;

  Future<List<DrawGiver>> _load() =>
      widget.repository.givers(widget.groupId, widget.exchangeId);

  void _reload() {
    final next = _load();
    setState(() {
      _givers = next;
    });
  }

  Future<void> _reveal([DrawGiver? person]) async {
    if (busy || _confirming) return;
    _confirming = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: Text(
            person == null
                ? '¿Revelar todas las asignaciones?'
                : '¿Revelar este resultado?',
          ),
          content: const Text(
            'Ver esta información puede arruinar la sorpresa. Confirma tu identidad y revisa que nadie más esté mirando.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Continuar'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      bool deviceConfirmed = false;
      await act(() async {
        deviceConfirmed = await widget.repository.confirmOnDevice();
      });
      if (!deviceConfirmed || !mounted) return;
      final verified = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (_) => _ConfirmIdentityDialog(repository: widget.repository),
      );
      if (verified != true || !mounted) return;

      List<RevealedAssignment>? rows;
      await act(() async {
        rows = await widget.repository.reveal(
          widget.groupId,
          widget.exchangeId,
          giverId: person?.id,
        );
      });
      final results = rows;
      if (results == null || !mounted) return;
      await showDialog<void>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(
            person == null ? 'Asignaciones reveladas' : 'Resultado revelado',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in results)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    '${item.giverName} regala a ${item.recipientName}',
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Ocultar resultados'),
            ),
          ],
        ),
      );
    } finally {
      _confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<DrawGiver>>(
    future: _givers,
    builder: (context, snapshot) => WorkspacePage(
      title: 'Revelación administrativa',
      wrapTitle: true,
      children: [
        const Text(
          'Los resultados se mantienen ocultos hasta que confirmes tu identidad.',
        ),
        const SizedBox(height: 12),
        WorkspaceNotice(message: failure, busy: busy),
        if (snapshot.connectionState != ConnectionState.done)
          const WorkspaceNotice(busy: true)
        else if (snapshot.hasError)
          WorkspaceNotice(
            message: workspaceMessage(snapshot.error!),
            onRetry: _reload,
          )
        else ...[
          OutlinedButton(
            onPressed: busy ? null : () => _reveal(),
            child: const Text('Revelar todas las asignaciones'),
          ),
          const SizedBox(height: 12),
          for (final person in snapshot.data!)
            WorkspaceCard(
              child: Row(
                children: [
                  Expanded(child: Text(person.name)),
                  IconButton(
                    tooltip: 'Revelar resultado de ${person.name}',
                    onPressed: busy ? null : () => _reveal(person),
                    icon: const Icon(Icons.visibility_outlined),
                  ),
                ],
              ),
            ),
        ],
      ],
    ),
  );
}

class _ConfirmIdentityDialog extends StatefulWidget {
  const _ConfirmIdentityDialog({required this.repository});

  final DrawResultsRepository repository;

  @override
  State<_ConfirmIdentityDialog> createState() => _ConfirmIdentityDialogState();
}

class _ConfirmIdentityDialogState extends State<_ConfirmIdentityDialog>
    with WorkspaceAction<_ConfirmIdentityDialog> {
  final _password = TextEditingController();

  Future<void> _confirm(DrawReauthMethod method) => act(() async {
    await widget.repository.reauthenticate(
      method,
      password: method == DrawReauthMethod.password ? _password.text : null,
    );
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
    }
  });

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final methods = widget.repository.reauthMethods;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('Confirma tu identidad'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (methods.isEmpty)
              const Text(
                'Esta cuenta no tiene un método de confirmación compatible.',
              ),
            if (methods.contains(DrawReauthMethod.password))
              TextField(
                controller: _password,
                enabled: !busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: workspaceField('Contraseña'),
              ),
            WorkspaceNotice(message: failure, busy: busy),
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          if (methods.contains(DrawReauthMethod.google))
            OutlinedButton(
              onPressed: busy ? null : () => _confirm(DrawReauthMethod.google),
              child: const Text('Confirmar con Google'),
            ),
          if (methods.contains(DrawReauthMethod.password))
            FilledButton(
              onPressed: busy
                  ? null
                  : () => _confirm(DrawReauthMethod.password),
              child: const Text('Confirmar contraseña'),
            ),
        ],
      ),
    );
  }
}
