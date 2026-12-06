import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../models/exchange_budget.dart';
import '../models/gift_exchange.dart';

class ExchangeFormPage extends StatefulWidget {
  const ExchangeFormPage({
    required this.repository,
    required this.groupId,
    required this.creatorUid,
    this.groupName,
    this.existing,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId;
  final String creatorUid;
  final String? groupName;
  final GiftExchange? existing;

  @override
  State<ExchangeFormPage> createState() => _ExchangeFormPageState();
}

class _ExchangeFormPageState extends State<ExchangeFormPage>
    with WorkspaceAction<ExchangeFormPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _description = TextEditingController(
    text: widget.existing?.description,
  );
  late final _budget = TextEditingController(
    text: ExchangeBudget.input(widget.existing?.budgetCents),
  );
  late DateTime? _date = widget.existing?.date;
  bool _selectDate = false;
  bool _dateRequired = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    if (busy || _selectDate) return;
    _selectDate = true;
    final today = DateUtils.dateOnly(DateTime.now());
    final selected = _date == null ? today : DateUtils.dateOnly(_date!);
    final last = DateTime(today.year + 10, 12, 31);
    final date = await showDatePicker(
      context: context,
      useRootNavigator: false,
      initialDate: selected,
      firstDate: selected.isBefore(today) ? selected : today,
      lastDate: selected.isAfter(last) ? selected : last,
      helpText: 'Fecha de entrega de regalos',
    );
    if (!mounted) return;
    setState(() {
      _selectDate = false;
      if (date != null) {
        _date = date;
        _dateRequired = false;
      }
    });
  }

  String? _validateBudget(String? raw) {
    try {
      ExchangeBudget.parse(raw ?? '');
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  void _submit() {
    if (busy) return;
    final valid = _form.currentState!.validate();
    final date = _date;
    setState(() => _dateRequired = date == null);
    if (!valid || date == null) return;
    FocusScope.of(context).unfocus();
    act(() async {
      final budget = ExchangeBudget.parse(_budget.text);
      if (widget.existing case final exchange?) {
        await widget.repository.editExchange(
          widget.groupId,
          exchange.id,
          _name.text,
          _description.text,
          date,
          budget,
        );
      } else {
        await widget.repository.createExchange(
          widget.groupId,
          widget.creatorUid,
          _name.text,
          _description.text,
          date,
          budget,
        );
      }
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: widget.existing == null ? 'Crear intercambio' : 'Editar intercambio',
    wrapTitle: true,
    maxWidth: 540,
    children: [
      Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _section(Icons.card_giftcard_outlined, 'Datos del intercambio', [
              if (widget.groupName case final group?) ...[
                Text('Grupo: $group'),
                const SizedBox(height: TocoSpace.sm),
              ],
              NameDescriptionFields(
                name: _name,
                description: _description,
                nameLabel: 'Nombre del intercambio',
                externalLabels: true,
              ),
            ]),
            _section(Icons.event_outlined, 'Fecha de entrega de regalos', [
              TocoActionButton(
                icon: Icons.calendar_month_outlined,
                onPressed: busy ? null : _pickDate,
                label: _date == null
                    ? 'Elegir fecha'
                    : MaterialLocalizations.of(context).formatFullDate(_date!),
              ),
              if (_dateRequired)
                const WorkspaceNotice(
                  message: 'Elige una fecha para el intercambio.',
                ),
            ]),
            _section(Icons.payments_outlined, 'Presupuesto en MXN (opcional)', [
              Semantics(
                label: 'Presupuesto en pesos mexicanos',
                child: TextFormField(
                  controller: _budget,
                  decoration: const InputDecoration(prefixText: r'$ '),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: _validateBudget,
                ),
              ),
              const SizedBox(height: TocoSpace.xs),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _budget,
                builder: (context, value, _) {
                  final error = _validateBudget(value.text);
                  return Text(
                    error == null
                        ? ExchangeBudget.label(ExchangeBudget.parse(value.text))
                        : 'Introduce un importe válido en MXN.',
                  );
                },
              ),
            ]),
          ],
        ),
      ),
      _section(Icons.checklist_outlined, 'Resumen de configuración', [
        Text(
          _date == null
              ? 'Falta elegir la fecha de entrega.'
              : 'Fecha de entrega seleccionada.',
        ),
        const SizedBox(height: TocoSpace.xs),
        Text(
          widget.existing == null
              ? 'Después de guardar el intercambio, selecciona participantes y agrega restricciones si las necesitas.'
              : 'Revisa los participantes y las restricciones en el detalle del intercambio.',
        ),
      ]),
      WorkspaceNotice(message: failure, busy: busy),
      const SizedBox(height: 20),
      TocoActionButton(
        primary: true,
        icon: Icons.check,
        onPressed: busy ? null : _submit,
        label: widget.existing == null
            ? 'Guardar intercambio'
            : 'Guardar cambios',
      ),
    ],
  );

  Widget _section(IconData icon, String title, List<Widget> children) =>
      WorkspaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TocoItemHeading(
              leading: TocoIconBadge(icon: icon, size: 36),
              title: title,
            ),
            const SizedBox(height: TocoSpace.sm),
            ...children,
          ],
        ),
      );
}
