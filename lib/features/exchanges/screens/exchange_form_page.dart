import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../models/exchange_budget.dart';

class ExchangeFormPage extends StatefulWidget {
  const ExchangeFormPage({
    required this.repository,
    required this.groupId,
    required this.creatorUid,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId;
  final String creatorUid;

  @override
  State<ExchangeFormPage> createState() => _ExchangeFormPageState();
}

class _ExchangeFormPageState extends State<ExchangeFormPage>
    with WorkspaceAction<ExchangeFormPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _budget = TextEditingController();
  DateTime? _date;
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
    final date = await showDatePicker(
      context: context,
      useRootNavigator: false,
      initialDate: _date ?? today,
      firstDate: today,
      lastDate: DateTime(today.year + 10, 12, 31),
      helpText: 'Fecha del intercambio',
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
      await widget.repository.createExchange(
        widget.groupId,
        widget.creatorUid,
        _name.text,
        _description.text,
        date,
        ExchangeBudget.parse(_budget.text),
      );
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: 'Crear intercambio',
    maxWidth: 540,
    children: [
      Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NameDescriptionFields(
              name: _name,
              description: _description,
              nameLabel: 'Nombre del intercambio',
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : _pickDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                _date == null
                    ? 'Elegir fecha'
                    : MaterialLocalizations.of(context).formatFullDate(_date!),
              ),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
            ),
            if (_dateRequired)
              const WorkspaceNotice(
                message: 'Elige una fecha para el intercambio.',
              ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _budget,
              decoration: workspaceField('Presupuesto en MXN (opcional)'),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _validateBudget,
            ),
          ],
        ),
      ),
      WorkspaceNotice(message: failure, busy: busy),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: busy ? null : _submit,
        child: const Text('Guardar borrador'),
      ),
    ],
  );
}
