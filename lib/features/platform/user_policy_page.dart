import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import '../../shared/widgets/workspace_widgets.dart';
import 'platform_identity.dart';
import 'platform_repository.dart';

class UserPolicyPage extends StatefulWidget {
  const UserPolicyPage({
    required this.repository,
    required this.operatorUid,
    required this.uid,
    required this.identity,
    super.key,
  });

  final PlatformRepository repository;
  final String operatorUid, uid;
  final PlatformIdentity identity;

  @override
  State<UserPolicyPage> createState() => _UserPolicyPageState();
}

class _UserPolicyPageState extends State<UserPolicyPage> {
  late final _admin = widget.repository.watchAdmin(widget.operatorUid);
  Future<Map>? _data;
  bool _changed = false;

  Future<Map> _load() {
    final future = widget.repository.action('userPolicy', {'uid': widget.uid});
    future.ignore();
    return future;
  }

  void _reload() => setState(() {
    _data = _load();
  });

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: _admin,
    builder: (_, admin) {
      if (admin.data != true || admin.hasError) {
        _data = null;
        return WorkspacePage(
          title: 'Permisos y límites',
          wrapTitle: true,
          children: [
            if (admin.data == false || admin.hasError)
              const WorkspaceNotice(
                message: 'Tu cuenta no tiene acceso a Superadministración.',
              )
            else
              const WorkspaceNotice(busy: true),
          ],
        );
      }
      return FutureBuilder<Map>(
        future: _data ??= _load(),
        builder: (_, snapshot) {
          if (snapshot.data case final policy?
              when snapshot.connectionState == ConnectionState.done) {
            return _PolicyEditor(
              repository: widget.repository,
              identity: widget.identity,
              uid: widget.uid,
              policy: policy,
              onChange: () {
                _changed = true;
              },
              onClose: () => Navigator.of(context).pop(_changed),
              onRefresh: _reload,
            );
          }
          return WorkspacePage(
            title: 'Permisos y límites',
            wrapTitle: true,
            children: [
              if (snapshot.hasError)
                WorkspaceNotice(
                  message: workspaceMessage(snapshot.error!),
                  onRetry: _reload,
                )
              else
                const WorkspaceNotice(busy: true),
            ],
          );
        },
      );
    },
  );
}

class _PolicyEditor extends StatefulWidget {
  const _PolicyEditor({
    required this.repository,
    required this.uid,
    required this.identity,
    required this.policy,
    required this.onChange,
    required this.onClose,
    required this.onRefresh,
  });

  final PlatformRepository repository;
  final String uid;
  final PlatformIdentity identity;
  final Map policy;
  final VoidCallback onChange, onClose, onRefresh;

  @override
  State<_PolicyEditor> createState() => _PolicyEditorState();
}

class _PolicyEditorState extends State<_PolicyEditor>
    with WorkspaceAction<_PolicyEditor> {
  final _form = GlobalKey<FormState>();
  late final Map _general = widget.policy['general'] as Map;
  late final Map _custom = Map.of(widget.policy['custom'] as Map);
  late String _savedMode = widget.policy['authorization'] as String;
  late String _mode = _savedMode;
  bool _savingLimits = false;
  late final _inputs = {
    for (final key in platformLimitLabels.keys)
      key: TextEditingController(text: _custom[key]?.toString()),
  };
  bool get _global => widget.policy['globalAdmin'] == true;
  bool get _dirty => _mode != _savedMode || _limitChanges.isNotEmpty;

  Map<String, Object?> get _limitChanges => {
    for (final entry in _inputs.entries)
      if (entry.value.text.trim() != (_custom[entry.key]?.toString() ?? ''))
        entry.key: int.tryParse(entry.value.text.trim()),
  };

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  Future<bool> _confirm(String title, String description) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(description),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _saveAuthorization() async {
    final mode = _mode;
    if (!await _confirm(
          'Cambiar autorización',
          'Cambiar de ${creationMode(_savedMode)} a ${creationMode(mode)}. La cuenta conservará sus grupos y roles existentes.',
        ) ||
        !mounted) {
      return;
    }
    _savingLimits = false;
    await act(() async {
      await widget.repository.action(mode == 'none' ? 'revoke' : 'grant', {
        'uid': widget.uid,
        'expectedMode': _savedMode,
        if (mode != 'none') 'mode': mode,
      });
      if (!mounted) return;
      setState(() {
        _savedMode = mode;
      });
      _saved('Autorización guardada.');
    });
  }

  Future<void> _saveLimits() async {
    if (!_form.currentState!.validate()) return;
    final changes = _limitChanges;
    final details = changes.entries
        .map(
          (entry) =>
              '${platformLimitLabels[entry.key]}: ${entry.value ?? 'usar el valor general'}',
        )
        .join('\n');
    if (!await _confirm(
          'Guardar límites personalizados',
          '$details\n\nEl cambio conserva los recursos y la autorización actuales.',
        ) ||
        !mounted) {
      return;
    }
    _savingLimits = true;
    await act(() async {
      await widget.repository.action('userLimits', {
        'uid': widget.uid,
        'limits': changes,
      });
      if (!mounted) return;
      setState(() {
        for (final entry in changes.entries) {
          if (entry.value == null) {
            _custom.remove(entry.key);
          } else {
            _custom[entry.key] = entry.value;
          }
          _inputs[entry.key]!.text = entry.value?.toString() ?? '';
        }
      });
      _saved('Límites guardados.');
    });
  }

  void _saved(String message) {
    widget.onChange();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _authorization() => WorkspaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Autorización para crear grupos',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: TocoSpace.md),
        if (_global)
          const Text(
            'Superadministración · creación de grupos sin límite funcional.',
          )
        else ...[
          const Text('Modalidad'),
          const SizedBox(height: TocoSpace.xs),
          DropdownButtonFormField<String>(
            initialValue: _mode,
            decoration: const InputDecoration(),
            isExpanded: true,
            items: [
              for (final mode in ['none', 'once', 'permanent'])
                DropdownMenuItem(value: mode, child: Text(creationMode(mode))),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() {
                    _mode = value ?? _savedMode;
                  }),
          ),
          const SizedBox(height: TocoSpace.md),
          Text(switch (_mode) {
            'once' => 'Puede crear un grupo adicional dentro del límite. El permiso se consume al crearlo.',
            'permanent' => 'Puede crear grupos mientras tenga capacidad en su límite efectivo.',
            _ => 'Puede solicitar autorización, unirse a grupos y participar en intercambios.',
          }),
          const SizedBox(height: TocoSpace.md),
          if (!_savingLimits) WorkspaceNotice(message: failure, busy: busy),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              onPressed: busy || _mode == _savedMode
                  ? null
                  : _saveAuthorization,
              child: const Text('Guardar autorización'),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _limit(String key) {
    final input = _inputs[key]!;
    final saved = _custom[key];
    final unlimited = key == 'groups' && _global;
    return WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            platformLimitLabels[key]!,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: TocoSpace.sm),
          Text('Valor general · ${_general[key]}'),
          Text('Valor personalizado · ${saved ?? 'Heredado'}'),
          Text(
            unlimited
                ? 'Límite efectivo · Sin límite funcional'
                : 'Límite efectivo · ${saved ?? _general[key]}',
          ),
          if (key == 'groups')
            Text('En uso · ${widget.policy['groups']} grupos'),
          if (!unlimited) ...[
            const SizedBox(height: TocoSpace.md),
            const Text('Nuevo valor personalizado'),
            const SizedBox(height: TocoSpace.xs),
            Semantics(
              label: 'Nuevo valor para ${platformLimitLabels[key]}',
              child: TextFormField(
                key: ValueKey('limit-$key'),
                controller: input,
                decoration: const InputDecoration(),
                keyboardType: TextInputType.number,
                enabled: !busy,
                validator: (text) {
                  final value = (text ?? '').trim();
                  if (value.isEmpty) return null;
                  final number = int.tryParse(value);
                  return number == null || number < 1 || number > 100
                      ? 'Escribe un número entero de 1 a 100.'
                      : null;
                },
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (input.text.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          input.clear();
                        }),
                  child: const Text('Restablecer valor general'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _leave() async {
    if (busy) return;
    if (!_dirty || await confirmDiscardChanges(context)) {
      if (mounted) widget.onClose();
    }
  }

  Future<void> _refresh() async {
    if (!_dirty || await confirmDiscardChanges(context)) {
      if (mounted) widget.onRefresh();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: WorkspacePage(
      title: 'Permisos y límites',
      wrapTitle: true,
      maxWidth: 620,
      actions: [
        IconButton(
          tooltip: 'Actualizar cuenta',
          onPressed: busy ? null : _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
      children: [
        WorkspaceCard(child: widget.identity),
        _authorization(),
        const SizedBox(height: TocoSpace.sm),
        Text(
          'Límites personalizados',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: TocoSpace.md),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final key in platformLimitLabels.keys) _limit(key),
              if (_savingLimits) WorkspaceNotice(message: failure, busy: busy),
              FilledButton(
                onPressed: busy || _limitChanges.isEmpty ? null : _saveLimits,
                child: const Text('Guardar límites personalizados'),
              ),
            ],
          ),
        ),
        const SizedBox(height: TocoSpace.md),
        _Usage(repository: widget.repository, uid: widget.uid),
      ],
    ),
  );
}

class _Usage extends StatefulWidget {
  const _Usage({required this.repository, required this.uid});

  final PlatformRepository repository;
  final String uid;

  @override
  State<_Usage> createState() => _UsageState();
}

class _UsageState extends State<_Usage> with WorkspaceAction<_Usage> {
  final _groups = <Map>[];
  String? _cursor;
  bool _loaded = false;

  Future<void> _load() => act(() async {
    final result = await widget.repository.action('userUsage', {
      'uid': widget.uid,
      'cursor': ?_cursor,
    });
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _groups.addAll((result['groups'] as List).cast<Map>());
      _cursor = result['cursor'] as String?;
    });
  });

  @override
  Widget build(BuildContext context) => WorkspaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkspaceNotice(message: failure, busy: busy),
        for (final group in _groups)
          Padding(
            padding: const EdgeInsets.only(bottom: TocoSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group['name'] as String,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text('Intercambios activos · ${group['active']}'),
                for (final exchange in (group['exchanges'] as List).cast<Map>())
                  Text(
                    '${exchange['name']} · ${exchange['participants']} participantes',
                  ),
                if ((group['active'] as int) >
                    (group['exchanges'] as List).length)
                  const Text(
                    'Se muestran los tres intercambios activos con fecha más próxima.',
                  ),
              ],
            ),
          ),
        if (_loaded && _groups.isEmpty)
          const Text('Esta cuenta no tiene grupos como propietaria.'),
        if (!_loaded || _cursor != null)
          OutlinedButton(
            onPressed: busy ? null : _load,
            child: Text(_loaded ? 'Ver más grupos' : 'Consultar uso por grupo'),
          ),
      ],
    ),
  );
}
