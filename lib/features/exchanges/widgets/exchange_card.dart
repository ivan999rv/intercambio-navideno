import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/detail_action.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../models/exchange_budget.dart';
import '../models/gift_exchange.dart';
import 'secret_paper_access.dart';

class ExchangeCard extends StatelessWidget {
  const ExchangeCard({
    required this.exchange,
    this.groupName,
    this.paperAccess,
    this.onOpen,
    super.key,
  });

  final GiftExchange exchange;
  final String? groupName;
  final Widget? paperAccess;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context)
        .formatFullDate(exchange.date);
    final pending = exchange.status == ExchangeStatus.deleting;
    return WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExchangePaperLayout(
            summary: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TocoItemHeading(
                  leading: TocoIconBadge(
                    icon: pending
                        ? Icons.delete_outline
                        : Icons.card_giftcard_outlined,
                  ),
                  title: exchange.name,
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (groupName case final name?) Text(name),
                      const SizedBox(height: TocoSpace.xs),
                      if (pending)
                        const Text('Eliminación pendiente')
                      else
                        ExchangeStatusBadge(exchange.status),
                    ],
                  ),
                ),
                if (!pending) ...[
                  const SizedBox(height: TocoSpace.sm),
                  ExchangeFact(Icons.calendar_today_outlined, date),
                  ExchangeFact(
                    Icons.payments_outlined,
                    ExchangeBudget.label(exchange.budgetCents),
                  ),
                  if (exchange.description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: TocoSpace.xs),
                      child: Text(exchange.description),
                    ),
                ],
              ],
            ),
            papers: paperAccess,
          ),
          if (onOpen case final action?) DetailAction(onPressed: action),
        ],
      ),
    );
  }
}

class ExchangeStatusBadge extends StatelessWidget {
  const ExchangeStatusBadge(this.status, {super.key});
  final ExchangeStatus status;

  @override
  Widget build(BuildContext context) => switch (status) {
    ExchangeStatus.drawn || ExchangeStatus.finished => TocoStatusBadge(
      status.label,
      color: TocoPalette.success,
      background: TocoPalette.successSoft,
    ),
    _ => TocoStatusBadge(status.label),
  };
}

class ExchangeFact extends StatelessWidget {
  const ExchangeFact(this.icon, this.label, {super.key});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: TocoSpace.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Icon(icon, size: 20, color: TocoPalette.cherry),
        ),
        const SizedBox(width: TocoSpace.sm),
        Expanded(child: Text(label)),
      ],
    ),
  );
}
