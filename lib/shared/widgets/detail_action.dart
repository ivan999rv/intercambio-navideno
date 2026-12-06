import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';

class DetailAction extends StatelessWidget {
  const DetailAction({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: TextButton.icon(
      onPressed: onPressed,
      iconAlignment: IconAlignment.end,
      style: TextButton.styleFrom(
        foregroundColor: TocoPalette.cherry,
        minimumSize: const Size(48, 48),
      ),
      label: const Text('Ver detalle', textAlign: TextAlign.end),
      icon: const Icon(Icons.arrow_forward, size: 16),
    ),
  );
}
