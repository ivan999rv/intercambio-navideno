import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import '../../features/groups/repositories/workspace_repository.dart';

String workspaceMessage(Object error) => error is WorkspaceFailure
    ? error.message
    : 'No pudimos completar la solicitud. Comprueba tu conexión y vuelve a intentarlo.';

Future<bool> confirmDiscardChanges(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('¿Descartar cambios?'),
        content: const Text(
          'Los cambios que todavía no guardaste se perderán.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Seguir editando'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    ) ??
    false;

class WorkspaceEdits extends StatefulWidget {
  const WorkspaceEdits({
    required this.dirty,
    required this.busy,
    required this.child,
    super.key,
  });

  final bool dirty;
  final bool busy;
  final Widget child;

  @override
  State<WorkspaceEdits> createState() => _WorkspaceEditsState();
}

class _WorkspaceEditsState extends State<WorkspaceEdits> {
  bool _confirming = false;

  Future<void> _discard() async {
    if (!widget.dirty || widget.busy || _confirming) return;
    _confirming = true;
    final discard = await confirmDiscardChanges(context);
    _confirming = false;
    if (discard && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.dirty && !widget.busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _discard();
    },
    child: widget.child,
  );
}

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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: TocoSpace.md),
            child: LinearProgressIndicator(semanticsLabel: 'Cargando'),
          ),
        if (message case final text?)
          DecoratedBox(
            decoration: BoxDecoration(
              color: onRetry == null
                  ? color.secondaryContainer
                  : color.errorContainer,
              borderRadius: BorderRadius.circular(TocoRadius.control),
            ),
            child: Padding(
              padding: const EdgeInsets.all(TocoSpace.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    onRetry == null ? Icons.info_outline : Icons.error_outline,
                    color: onRetry == null
                        ? color.onSecondaryContainer
                        : color.error,
                  ),
                  const SizedBox(width: TocoSpace.sm),
                  Expanded(
                    child: Semantics(liveRegion: true, child: Text(text)),
                  ),
                ],
              ),
            ),
          ),
        if (onRetry != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: onRetry,
              child: const Text('Reintentar'),
            ),
          ),
      ],
    );
  }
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
    this.actions,
    this.titleStyle,
    super.key,
  });

  final String title;
  final List<Widget> children;
  final double maxWidth;
  final bool wrapTitle;
  final List<Widget>? actions;
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: actions,
      toolbarHeight: wrapTitle
          ? MediaQuery.textScalerOf(context)
                .scale(kToolbarHeight)
                .clamp(kToolbarHeight, 120.0)
          : null,
      title: Text(
        title,
        style: titleStyle,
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
    padding: const EdgeInsets.only(top: TocoSpace.xl, bottom: TocoSpace.md),
    child: Semantics(
      header: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final theme = Theme.of(context).textTheme;
          final compact =
              constraints.maxWidth < 300 &&
              MediaQuery.textScalerOf(context).scale(16) > 24;
          return Text(
            text,
            style: compact ? theme.titleLarge : theme.headlineSmall,
          );
        },
      ),
    ),
  );
}

class WorkspaceCard extends StatelessWidget {
  const WorkspaceCard({
    required this.child,
    this.onTap,
    this.tint,
    this.margin = const EdgeInsets.only(bottom: TocoSpace.md),
    this.padding = const EdgeInsets.all(TocoSpace.lg),
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color? tint;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card.outlined(
    color: tint ?? Theme.of(context).colorScheme.surface,
    margin: margin,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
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
    popUpAnimationStyle: AnimationStyle(
      duration: TocoMotion.durationOf(context),
      reverseDuration: TocoMotion.durationOf(context),
    ),
    itemBuilder: itemBuilder,
    onSelected: onSelected,
  );
}

InputDecoration workspaceField(String label) => InputDecoration(
  labelText: label,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  errorMaxLines: 4,
);

class NameDescriptionFields extends StatelessWidget {
  const NameDescriptionFields({
    required this.name,
    required this.description,
    required this.nameLabel,
    this.onChanged,
    this.externalLabels = false,
    super.key,
  });

  final TextEditingController name;
  final TextEditingController description;
  final String nameLabel;
  final ValueChanged<String>? onChanged;
  final bool externalLabels;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _field(
        nameLabel,
        TextFormField(
          controller: name,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 80,
          textInputAction: TextInputAction.next,
          onChanged: onChanged,
          decoration: _decoration(nameLabel),
          validator: (value) =>
              (value?.trim().isEmpty ?? true) ? 'Escribe un nombre.' : null,
        ),
      ),
      const SizedBox(height: 12),
      _field(
        'Descripción (opcional)',
        TextFormField(
          controller: description,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 500,
          minLines: 2,
          maxLines: 4,
          onChanged: onChanged,
          decoration: _decoration('Descripción (opcional)'),
        ),
      ),
    ],
  );

  InputDecoration _decoration(String label) => externalLabels
      ? const InputDecoration(errorMaxLines: 4)
      : workspaceField(label);

  Widget _field(String label, Widget field) => externalLabels
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label),
            const SizedBox(height: TocoSpace.xs),
            Semantics(label: label, child: field),
          ],
        )
      : field;
}
