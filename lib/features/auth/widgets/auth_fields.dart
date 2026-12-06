import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../validators/auth_validators.dart';

InputDecoration _decoration(IconData icon, {String? helper, Widget? suffix}) =>
    InputDecoration(
      prefixIcon: Icon(icon, size: 20),
      prefixIconColor: TocoPalette.goldInk,
      errorMaxLines: 4,
      helperMaxLines: 6,
      helperText: helper,
      suffixIcon: suffix,
    );

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label, {required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Text(label, style: Theme.of(context).textTheme.titleSmall),
      ),
      const SizedBox(height: TocoSpace.sm),
      Semantics(label: label, child: child),
    ],
  );
}

class NameField extends StatelessWidget {
  const NameField({required this.controller, super.key});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => _FieldLabel(
    'Nombre completo',
    child: TextFormField(
      controller: controller,
      textCapitalization: TextCapitalization.words,
      autofillHints: const [AutofillHints.name],
      textInputAction: TextInputAction.next,
      decoration: _decoration(Icons.person_outline),
      validator: AuthValidators.name,
    ),
  );
}

class EmailField extends StatelessWidget {
  const EmailField({required this.controller, this.onSubmitted, super.key});

  final TextEditingController controller;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => _FieldLabel(
    'Correo electrónico',
    child: TextFormField(
      controller: controller,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      textInputAction: onSubmitted == null
          ? TextInputAction.next
          : TextInputAction.done,
      autocorrect: false,
      decoration: _decoration(Icons.mail_outline),
      validator: AuthValidators.email,
      onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
    ),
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
  Widget build(BuildContext context) => _FieldLabel(
    widget.label,
    child: TextFormField(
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
        Icons.lock_outline,
        helper: widget.helper,
        suffix: IconButton(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          tooltip: _visible ? 'Ocultar contraseña' : 'Mostrar contraseña',
          icon: Icon(
            _visible
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
          onPressed: () => setState(() => _visible = !_visible),
        ),
      ),
    ),
  );
}
