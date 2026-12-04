import 'package:material_ui/material_ui.dart';

import '../../features/groups/repositories/workspace_repository.dart';

String workspaceMessage(Object error) => error is WorkspaceFailure
    ? error.message
    : 'No pudimos completar la solicitud. Comprueba tu conexión y vuelve a intentarlo.';

mixin WorkspaceAction<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? failure;

  Future<void> act(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      failure = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => failure = workspaceMessage(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class WorkspaceNotice extends StatelessWidget {
  const WorkspaceNotice({
    this.message,
    this.busy = false,
    this.onRetry,
    super.key,
  });

  final String? message;
  final bool busy;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (busy)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: LinearProgressIndicator(semanticsLabel: 'Cargando'),
        ),
      if (message case final text?)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Semantics(liveRegion: true, child: Text(text)),
        ),
      if (onRetry != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onRetry,
            child: const Text('Reintentar'),
          ),
        ),
    ],
  );
}

class WorkspaceContent extends StatelessWidget {
  const WorkspaceContent({
    required this.children,
    this.maxWidth = 840,
    super.key,
  });

  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: children,
      ),
    ),
  );
}

class WorkspacePage extends StatelessWidget {
  const WorkspacePage({
    required this.title,
    required this.children,
    this.maxWidth = 680,
    this.wrapTitle = false,
    super.key,
  });

  final String title;
  final List<Widget> children;
  final double maxWidth;
  final bool wrapTitle;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      toolbarHeight: wrapTitle
          ? MediaQuery.textScalerOf(context)
                .scale(kToolbarHeight)
                .clamp(kToolbarHeight, 120.0)
          : null,
      title: Text(
        title,
        maxLines: wrapTitle ? 2 : null,
        overflow: wrapTitle ? TextOverflow.ellipsis : null,
      ),
    ),
    body: SafeArea(
      child: WorkspaceContent(maxWidth: maxWidth, children: children),
    ),
  );
}

class WorkspaceHeading extends StatelessWidget {
  const WorkspaceHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 10),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.headlineSmall),
    ),
  );
}

class WorkspaceCard extends StatelessWidget {
  const WorkspaceCard({required this.child, this.onTap, this.tint, super.key});

  final Widget child;
  final VoidCallback? onTap;
  final Color? tint;

  @override
  Widget build(BuildContext context) => Card.outlined(
    color: tint ?? Theme.of(context).colorScheme.surface,
    margin: const EdgeInsets.only(bottom: 12),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

class WorkspaceMenu<T> extends StatelessWidget {
  const WorkspaceMenu({
    required this.label,
    required this.itemBuilder,
    required this.onSelected,
    this.enabled = true,
    super.key,
  });

  final String label;
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: label,
    icon: const Icon(Icons.more_vert),
    enabled: enabled,
    position: PopupMenuPosition.under,
    requestFocus: true,
    color: Theme.of(context).colorScheme.surface,
    elevation: 4,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    itemBuilder: itemBuilder,
    onSelected: onSelected,
  );
}

InputDecoration workspaceField(String label) => InputDecoration(
  labelText: label,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
  errorMaxLines: 4,
);

class NameDescriptionFields extends StatelessWidget {
  const NameDescriptionFields({
    required this.name,
    required this.description,
    required this.nameLabel,
    super.key,
  });

  final TextEditingController name;
  final TextEditingController description;
  final String nameLabel;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextFormField(
        controller: name,
        textCapitalization: TextCapitalization.sentences,
        maxLength: 80,
        textInputAction: TextInputAction.next,
        decoration: workspaceField(nameLabel),
        validator: (value) =>
            (value?.trim().isEmpty ?? true) ? 'Escribe un nombre.' : null,
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: description,
        textCapitalization: TextCapitalization.sentences,
        maxLength: 500,
        minLines: 2,
        maxLines: 4,
        decoration: workspaceField('Descripción (opcional)'),
      ),
    ],
  );
}
