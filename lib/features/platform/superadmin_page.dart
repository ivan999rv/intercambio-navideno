import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import '../../shared/widgets/toco_feedback.dart';
import '../../shared/widgets/workspace_widgets.dart';
import '../../shared/widgets/toco_layout.dart';
import 'platform_identity.dart';
import 'platform_repository.dart';
import 'user_policy_page.dart';

enum _Panel {
  overview('Resumen'),
  users('Usuarios'),
  requests('Solicitudes'),
  history('Historial'),
  limits('Límites');

  const _Panel(this.label);
  final String label;
}

class SuperadminPage extends StatefulWidget {
  const SuperadminPage({
    required this.repository,
    required this.uid,
    this.openRequests = false,
    super.key,
  });

  final PlatformRepository repository;
  final String uid;
  final bool openRequests;

  @override
  State<SuperadminPage> createState() => _SuperadminPageState();
}

class _SuperadminPageState extends State<SuperadminPage>
    with WorkspaceAction<SuperadminPage> {
  late final _admin = widget.repository.watchAdmin(widget.uid);
  late var _panel = widget.openRequests ? _Panel.requests : _Panel.overview;
  final _search = TextEditingController();
  String _searchTerm = '', _searchField = 'name', _mode = 'all';
  bool _pending = true, _more = false;
  String? _requestUser;
  Map? _cursor;
  Map? _summary;
  final _items = <Map>[];
  bool _loaded = false;
  Future<Map>? _reading;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<Map> _request([Map? cursor]) => widget.repository.action(
    _panel == _Panel.limits ? 'overview' : _panel.name,
    {
      if (_panel == _Panel.users) ...{
        'search': _searchTerm,
        'field': _searchField,
        'filter': _mode,
      },
      if (_panel == _Panel.requests) ...{
        'pending': _pending,
        'uid': ?_requestUser,
      },
      'cursor': ?cursor,
    },
  );

  void _reload() => setState(() {
    _items.clear();
    _summary = null;
    _cursor = null;
    _loaded = false;
    _reading = null;
  });

  void _load({bool next = false}) {
    if (_reading != null) return;
    final pending = _request(next ? _cursor : null);
    _reading = pending;
    _more = next;
    pending.then<void>(
      (response) {
        if (!mounted || _reading != pending) return;
        setState(() {
          _reading = null;
          _loaded = true;
          failure = null;
          if (response['items'] case final List items) {
            _items.addAll(items.cast<Map>());
            _cursor = response['cursor'] as Map?;
          } else {
            _summary = response;
          }
        });
      },
      onError: (Object error) {
        if (!mounted || _reading != pending) return;
        setState(() {
          _reading = null;
          _loaded = true;
          failure = workspaceMessage(error);
        });
      },
    );
  }

  void _switch(_Panel target) {
    if (_panel == target) return;
    setState(() {
      _panel = target;
      failure = null;
    });
    _reload();
  }

  String _date(BuildContext context, Object? value) {
    if (value is! num) return 'Sin fecha';
    final time = DateTime.fromMillisecondsSinceEpoch(value.toInt());
    final material = MaterialLocalizations.of(context);
    return '${material.formatCompactDate(time)} · ${material.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
  }

  Future<void> _mutate(String action, Map<String, Object> fields) => act(
    () async {
      await widget.repository.action(action, fields);
      if (mounted) {
        _reload();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Cambios guardados.')));
      }
    },
  );

  Future<void> _choose(String action, Map<String, Object> fields) async {
    final value = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(
          action == 'approve' ? 'Aprobar solicitud' : 'Conceder autorización',
        ),
        children: [
          for (final kind in ['once', 'permanent'])
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(kind),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(creationMode(kind)),
              ),
            ),
        ],
      ),
    );
    if (mounted && value != null) {
      await _mutate(action, {...fields, 'mode': value});
    }
  }

  Future<void> _reject(String id) async {
    final reason = TextEditingController();
    try {
      final text = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Rechazar solicitud'),
          scrollable: true,
          content: TextField(
            controller: reason,
            maxLength: 500,
            maxLines: 3,
            decoration: workspaceField('Motivo opcional'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(reason.text),
              child: const Text('Rechazar'),
            ),
          ],
        ),
      );
      if (mounted && text != null) {
        await _mutate('reject', {'requestId': id, 'reason': text});
      }
    } finally {
      reason.dispose();
    }
  }

  Future<void> _openPolicy(String uid, PlatformIdentity identity) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => UserPolicyPage(
          repository: widget.repository,
          operatorUid: widget.uid,
          uid: uid,
          identity: identity,
        ),
      ),
    );
    if (changed == true && mounted) _reload();
  }

  Widget _user(Map entry) {
    final uid = entry['uid'] as String;
    final identity = PlatformIdentity.fromMap(entry);
    final groupLimit = entry['groupLimit'];
    return _card([
      identity,
      Text('Registro · ${_date(context, entry['createdAt'])}'),
      TocoStatusBadge(
        entry['globalAdmin'] == true
            ? 'Superadministración'
            : creationMode(entry['authorization'] as String?),
      ),
      Text(
        'Grupos como propietario · ${entry['groups']} de ${groupLimit ?? 'sin límite funcional'}',
      ),
      Text('Solicitud · ${creationStatus(entry['requestStatus'] as String?)}'),
      if ((entry['customLimits'] as num? ?? 0) > 0)
        const TocoStatusBadge('Límites personalizados'),
      Wrap(
        spacing: TocoSpace.sm,
        runSpacing: TocoSpace.xs,
        children: [
          FilledButton.tonal(
            onPressed: busy ? null : () => _openPolicy(uid, identity),
            child: const Text('Administrar permisos y límites'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () {
                    setState(() {
                      _requestUser = uid;
                      _panel = _Panel.requests;
                      _pending = false;
                    });
                    _reload();
                  },
            child: const Text('Ver solicitudes'),
          ),
        ],
      ),
    ]);
  }

  Widget _ticket(Map entry) {
    final id = entry['id'] as String;
    final uid = entry['uid'] as String?;
    final resolved = entry['resolvedAt'];
    final identity = PlatformIdentity.fromMap(entry['requester'] as Map?);
    final status = entry['status'] as String?;
    return _card([
      identity,
      TocoStatusBadge(
        creationStatus(status),
        color: status == 'approved' ? TocoPalette.success : TocoPalette.goldInk,
        background: status == 'approved'
            ? TocoPalette.successSoft
            : TocoPalette.goldSoft,
      ),
      Text(entry['reason'] as String? ?? 'Motivo no disponible'),
      Text('Enviada · ${_date(context, entry['createdAt'])}'),
      if (resolved != null) ...[
        Text('Resuelta · ${_date(context, resolved)}'),
        if (status == 'approved')
          Text(creationMode(entry['authorization'] as String?)),
        if (entry['decisionReason'] case final String reason
            when reason.isNotEmpty)
          Text(reason),
      ],
      if (status == 'pending' && uid != widget.uid)
        Wrap(
          spacing: TocoSpace.sm,
          runSpacing: TocoSpace.xs,
          children: [
            if (identity.status == 'registered')
              FilledButton(
                onPressed: busy
                    ? null
                    : () => _choose('approve', {'requestId': id}),
                child: const Text('Aprobar'),
              ),
            OutlinedButton(
              onPressed: busy ? null : () => _reject(id),
              child: const Text('Rechazar'),
            ),
          ],
        ),
      if (uid != null) PlatformIds({'Solicitante': uid}),
    ]);
  }

  Widget _audit(Map entry) {
    final actorUid = entry['actorUid'] as String?;
    final targetUid = entry['targetUid'] as String?;
    final changes = entry['changes'] as Map?;
    final before = changes?['before'] as Map?;
    final after = changes?['after'] as Map?;
    final beforeLimits = before?['limits'] as Map?;
    final afterLimits = after?['limits'] as Map?;
    return _card([
      Text(switch (entry['action']) {
        'bootstrap' => 'Alta inicial de superadministración',
        'grant' => 'Autorización concedida',
        'revoke' => 'Autorización retirada',
        'approve' => 'Solicitud aprobada',
        'reject' => 'Solicitud rechazada',
        'limits' => 'Límites generales actualizados',
        'userLimits' => 'Límites personalizados actualizados',
        _ => 'Acción administrativa',
      }, style: Theme.of(context).textTheme.titleMedium),
      Text('${_date(context, entry['createdAt'])} · Operación completada'),
      const Text('Responsable'),
      PlatformIdentity.fromMap(entry['actor'] as Map?),
      if (targetUid != null) ...[
        const Text('Cuenta afectada'),
        PlatformIdentity.fromMap(entry['target'] as Map?),
      ],
      if (after?['authorization'] case final String mode)
        Text(
          '${creationMode(before?['authorization'] as String?)} → ${creationMode(mode)}',
        )
      else if (entry['authorization'] case final String mode
          when mode != 'none')
        Text(creationMode(mode)),
      if (beforeLimits != null && afterLimits != null)
        for (final field in platformLimitLabels.entries)
          if (beforeLimits[field.key] != afterLimits[field.key])
            Text(
              '${field.value} · ${beforeLimits[field.key] ?? 'Heredado'} → ${afterLimits[field.key] ?? 'Heredado'}',
            ),
      if (actorUid != null || targetUid != null)
        PlatformIds({'Responsable': ?actorUid, 'Cuenta afectada': ?targetUid}),
    ]);
  }

  Widget _card(List<Widget> children) => WorkspaceCard(
    padding: const EdgeInsets.all(TocoSpace.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0) const SizedBox(height: TocoSpace.sm),
          child,
        ],
      ],
    ),
  );

  List<Widget> _body(BuildContext context) {
    if (!_loaded && _reading == null) _load();
    final summary = _summary;
    return [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final panel in _Panel.values)
            ChoiceChip(
              label: Text(panel.label),
              selected: _panel == panel,
              onSelected: busy ? null : (_) => _switch(panel),
            ),
        ],
      ),
      const SizedBox(height: TocoSpace.xl),
      if (_panel == _Panel.users) ...[
        const Text('Buscar por inicio del nombre o correo'),
        const SizedBox(height: TocoSpace.xs),
        Semantics(
          label: 'Buscar usuarios',
          child: TextField(
            controller: _search,
            maxLength: 120,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search)),
            onSubmitted: (value) {
              _searchTerm = value.trim();
              _reload();
            },
          ),
        ),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              label: const Text('Nombre'),
              selected: _searchField == 'name',
              onSelected: (_) {
                _searchField = 'name';
                _reload();
              },
            ),
            ChoiceChip(
              label: const Text('Correo'),
              selected: _searchField == 'email',
              onSelected: (_) {
                _searchField = 'email';
                _reload();
              },
            ),
            TextButton(
              onPressed: () {
                _searchTerm = _search.text.trim();
                _reload();
              },
              child: const Text('Buscar'),
            ),
          ],
        ),
        const Text('Filtrar autorización'),
        const SizedBox(height: TocoSpace.xs),
        DropdownButtonFormField<String>(
          initialValue: _mode,
          isExpanded: true,
          decoration: const InputDecoration(),
          items: [
            for (final item in ['all', 'none', 'once', 'permanent'])
              DropdownMenuItem(
                value: item,
                child: Text(item == 'all' ? 'Todas' : creationMode(item)),
              ),
          ],
          onChanged: (value) {
            _mode = value ?? 'all';
            _reload();
          },
        ),
        const SizedBox(height: 12),
      ],
      if (_panel == _Panel.requests) ...[
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('Solo pendientes'),
              selected: _pending,
              onSelected: (value) {
                _pending = value;
                _reload();
              },
            ),
            if (_requestUser != null)
              TextButton(
                onPressed: () {
                  _requestUser = null;
                  _reload();
                },
                child: const Text('Ver todas las cuentas'),
              ),
          ],
        ),
        const SizedBox(height: TocoSpace.lg),
      ],
      WorkspaceNotice(
        message: failure,
        busy: busy || (_reading != null && !_more),
        onRetry: failure == null ? null : _reload,
      ),
      if (summary != null && _panel == _Panel.overview)
        TocoActionGrid(
          maxColumns: 3,
          minColumnWidth: 200,
          children: [
            for (final entry in {
              'Usuarios registrados': 'users',
              'Grupos existentes': 'groups',
              'Intercambios existentes': 'exchanges',
              'Creadores autorizados': 'creators',
              'Solicitudes pendientes': 'pending',
            }.entries)
              WorkspaceCard(
                margin: EdgeInsets.zero,
                tint: TocoPalette.ivory,
                padding: const EdgeInsets.all(TocoSpace.md),
                child: Row(
                  children: [
                    Expanded(child: Text(entry.key)),
                    const SizedBox(width: TocoSpace.sm),
                    Text(
                      '${summary[entry.value]}',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(color: TocoPalette.cherry),
                    ),
                  ],
                ),
              ),
          ],
        ),
      if (summary != null && _panel == _Panel.limits) ...[
        Text(
          'Valores generales de la plataforma',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'Las cuentas heredan estos valores. Puedes cambiar los límites de una cuenta desde Usuarios.',
        ),
        const SizedBox(height: TocoSpace.lg),
        _LimitsEditor(
          key: ValueKey(summary),
          values: summary['limits'] as Map,
          busy: busy,
          onSave: (values) => _mutate('limits', {'limits': values}),
        ),
        if (summary['registration'] case final Map registration)
          _RegistrationCapacity(
            key: ValueKey((
              registration['maximum'],
              registration['open'],
              registration['total'],
            )),
            data: registration,
            busy: busy,
            onSave: (maximum, open) => _mutate('updateRegistrationPolicy', {
              'maximum': maximum,
              'open': open,
            }),
          ),
      ],
      if (_loaded && failure == null && summary == null && _items.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('Sin resultados en esta página.'),
        ),
      for (final item in _items)
        switch (_panel) {
          _Panel.users => _user(item),
          _Panel.requests => _ticket(item),
          _Panel.history => _audit(item),
          _ => const SizedBox.shrink(),
        },
      if (_cursor != null)
        OutlinedButton(
          onPressed: _reading == null
              ? () => setState(() {
                  _load(next: true);
                })
              : null,
          child: Text(_reading != null ? 'Cargando…' : 'Cargar más'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: _admin,
    builder: (context, admin) => WorkspacePage(
      title: 'Superadministración',
      titleStyle:
          MediaQuery.sizeOf(context).width < 390 &&
              MediaQuery.textScalerOf(context).scale(16) > 24
          ? Theme.of(context).textTheme.titleSmall
          : null,
      wrapTitle: true,
      maxWidth: 780,
      actions: admin.data == true
          ? [
              IconButton(
                tooltip: 'Actualizar panel',
                onPressed: busy ? null : _reload,
                icon: const Icon(Icons.refresh),
              ),
            ]
          : null,
      children: admin.data == true
          ? _body(context)
          : [
              if (admin.hasError || admin.data == false)
                const WorkspaceNotice(
                  message: 'Tu cuenta no tiene acceso a Superadministración.',
                )
              else
                const WorkspaceNotice(busy: true),
            ],
    ),
  );
}

class _RegistrationCapacity extends StatefulWidget {
  const _RegistrationCapacity({
    required this.data,
    required this.busy,
    required this.onSave,
    super.key,
  });

  final Map data;
  final bool busy;
  final Future<void> Function(int, bool) onSave;

  @override
  State<_RegistrationCapacity> createState() => _RegistrationCapacityState();
}

class _RegistrationCapacityState extends State<_RegistrationCapacity> {
  late final _maximum = TextEditingController(
    text: '${widget.data['maximum']}',
  );
  late var _open = widget.data['open'] == true;
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _maximum.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final maximum = int.parse(_maximum.text.trim());
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Guardar la capacidad de registro?'),
        content: const Text(
          'El cambio se aplica a las nuevas cuentas. Las cuentas existentes conservan el acceso.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await widget.onSave(maximum, _open);
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.data['initialized'] == true;
    final total = widget.data['total'] as int;
    final maximum = widget.data['maximum'] as int;
    return WorkspaceCard(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const WorkspaceHeading('Capacidad de registro'),
            if (!initial)
              const Text(
                'El registro está suspendido hasta inicializar el censo de cuentas.',
              )
            else ...[
              Text(
                'Cuentas contabilizadas $total · Lugares disponibles ${(maximum - total).clamp(0, maximum)}',
              ),
              const SizedBox(height: TocoSpace.md),
              TextFormField(
                controller: _maximum,
                keyboardType: TextInputType.number,
                enabled: !widget.busy,
                decoration: const InputDecoration(
                  labelText: 'Máximo de cuentas',
                ),
                validator: (value) {
                  final parsed = int.tryParse(value?.trim() ?? '');
                  return parsed == null || parsed < 1 || parsed > 50000
                      ? 'Usa un entero entre 1 y 50,000.'
                      : null;
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _open,
                title: const Text('Permitir nuevos registros'),
                onChanged: widget.busy
                    ? null
                    : (value) => setState(() => _open = value),
              ),
              FilledButton(
                onPressed: widget.busy ? null : _save,
                child: const Text('Guardar capacidad'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LimitsEditor extends StatefulWidget {
  const _LimitsEditor({
    required this.values,
    required this.busy,
    required this.onSave,
    super.key,
  });
  final Map values;
  final bool busy;
  final ValueChanged<Map<String, int>> onSave;

  @override
  State<_LimitsEditor> createState() => _LimitsEditorState();
}

class _LimitsEditorState extends State<_LimitsEditor> {
  static const labels = {
    'groups': 'Grupos por creador',
    'exchanges': 'Intercambios activos por grupo',
    'participants': 'Participantes por intercambio',
  };
  final _form = GlobalKey<FormState>();
  late final _inputs = {
    for (final key in labels.keys)
      key: TextEditingController(text: '${widget.values[key]}'),
  };

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in labels.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              controller: _inputs[entry.key],
              enabled: !widget.busy,
              decoration: workspaceField(entry.value),
              keyboardType: TextInputType.number,
              validator: (text) {
                final value = int.tryParse(text ?? '');
                return value == null || value < 1 || value > 100
                    ? 'Escribe un número entre 1 y 100.'
                    : null;
              },
            ),
          ),
        const Text(
          'Se conserva una solicitud pendiente por cuenta. Los nuevos límites se aplican al crear recursos.',
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: widget.busy
              ? null
              : () {
                  if (_form.currentState!.validate()) {
                    widget.onSave({
                      for (final entry in _inputs.entries)
                        entry.key: int.parse(entry.value.text),
                    });
                  }
                },
          child: const Text('Guardar límites'),
        ),
      ],
    ),
  );
}
