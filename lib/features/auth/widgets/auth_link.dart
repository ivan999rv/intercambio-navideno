import 'package:material_ui/material_ui.dart';

class AuthLink extends StatelessWidget {
  const AuthLink({required this.label, required this.onPressed, super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    child: Text(label, textAlign: TextAlign.center),
  );
}
