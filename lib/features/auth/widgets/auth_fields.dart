import 'package:material_ui/material_ui.dart';

import '../validators/auth_validators.dart';

InputDecoration _decoration(String label, {String? helper, Widget? suffix}) =>
    InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      errorMaxLines: 4,
      helperMaxLines: 3,
      helperText: helper,
      suffixIcon: suffix,
    );

class NameField extends StatelessWidget {
  const NameField({required this.controller, super.key});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    textCapitalization: TextCapitalization.words,
    autofillHints: const [AutofillHints.name],
    textInputAction: TextInputAction.next,
    decoration: _decoration('Nombre completo'),
    validator: AuthValidators.name,
  );
}

class EmailField extends StatelessWidget {
  const EmailField({required this.controller, this.onSubmitted, super.key});

  final TextEditingController controller;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.emailAddress,
    autofillHints: const [AutofillHints.email],
    textInputAction: onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    autocorrect: false,
    decoration: _decoration('Correo electrónico'),
    validator: AuthValidators.email,
    onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
  );
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    required this.controller,
    required this.label,
    required this.validator,
    this.isNew = false,
    this.helper,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;
  final bool isNew;
  final FormFieldValidator<String> validator;
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    validator: widget.validator,
    obscureText: !_visible,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: widget.isNew
        ? const [AutofillHints.newPassword]
        : const [AutofillHints.password],
    textInputAction: widget.onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    onFieldSubmitted: widget.onSubmitted == null
        ? null
        : (_) => widget.onSubmitted!(),
    decoration: _decoration(
      widget.label,
      helper: widget.helper,
      suffix: IconButton(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        tooltip: _visible ? 'Ocultar contraseña' : 'Mostrar contraseña',
        icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
        onPressed: () => setState(() => _visible = !_visible),
      ),
    ),
  );
}
