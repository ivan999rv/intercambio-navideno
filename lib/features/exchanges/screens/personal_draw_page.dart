import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../models/draw_result.dart';
import '../models/exchange_budget.dart';
import '../repositories/draw_results_repository.dart';

class PersonalDrawPage extends StatefulWidget {
  const PersonalDrawPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    required this.giver,
    super.key,
  });

  final DrawResultsRepository repository;
  final String groupId;
  final String exchangeId;
  final DrawGiver giver;

  @override
  State<PersonalDrawPage> createState() => _PersonalDrawPageState();
}

class _PersonalDrawPageState extends State<PersonalDrawPage>
    with WorkspaceAction<PersonalDrawPage> {
  PersonalDrawResult? _result;

  Future<void> _openGift() => act(() async {
    final result = await widget.repository.personalResult(
      widget.groupId,
      widget.exchangeId,
      widget.giver.id,
    );
    if (mounted) setState(() => _result = result);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = _result;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 360);
    final notes = result?.notes;
    return WorkspacePage(
      title: '¿Quién te Tocó?',
      wrapTitle: true,
      maxWidth: 540,
      children: [
        WorkspaceHeading(widget.giver.name),
        WorkspaceNotice(message: failure, busy: busy),
        AnimatedSwitcher(
          duration: duration,
          child: result == null
              ? WorkspaceCard(
                  key: const ValueKey('closed-gift'),
                  child: Column(
                    children: [
                      Icon(
                        Icons.card_giftcard_outlined,
                        size: 64,
                        color: theme.colorScheme.secondary,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: busy ? null : _openGift,
                        child: const Text('Abrir regalo'),
                      ),
                    ],
                  ),
                )
              : TweenAnimationBuilder<double>(
                  key: const ValueKey('open-gift'),
                  tween: Tween(
                    begin: duration == Duration.zero ? 1 : 0.94,
                    end: 1,
                  ),
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: WorkspaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.redeem_outlined,
                          size: 48,
                          color: theme.colorScheme.secondary,
                        ),
                        const SizedBox(height: 12),
                        const Text('Te tocó regalar a'),
                        Semantics(
                          header: true,
                          liveRegion: true,
                          child: Text(
                            result.recipientName,
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(ExchangeBudget.label(result.budgetCents)),
                        Text(
                          'Entrega: ${MaterialLocalizations.of(context).formatFullDate(result.deliveryDate)}',
                        ),
                        const WorkspaceHeading('Gustos y preferencias'),
                        if (notes == null ||
                            [
                              notes.likes,
                              notes.preferences,
                              notes.ideas,
                            ].every((text) => text.isEmpty))
                          const Text('No hay preferencias disponibles.'),
                        if (notes != null)
                          for (final (label, value) in [
                            ('Gustos', notes.likes),
                            ('Preferencias', notes.preferences),
                            ('Ideas de regalos', notes.ideas),
                          ])
                            if (value.isNotEmpty) ...[
                              Text(label, style: theme.textTheme.titleSmall),
                              Text(value),
                              const SizedBox(height: 8),
                            ],
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
