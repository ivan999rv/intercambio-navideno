import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../models/exchange_budget.dart';
import '../models/gift_exchange.dart';

class ExchangeCard extends StatelessWidget {
  const ExchangeCard({
    required this.exchange,
    this.groupName,
    this.onAdvance,
    this.onOpen,
    super.key,
  });

  final GiftExchange exchange;
  final String? groupName;
  final VoidCallback? onAdvance;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context)
        .formatFullDate(exchange.date);
    return WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TocoItemHeading(
            leading: const TocoIconBadge(icon: Icons.card_giftcard_outlined),
            title: exchange.name,
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (groupName case final name?) Text(name),
                const SizedBox(height: TocoSpace.xs),
                ExchangeStatusBadge(exchange.status),
              ],
            ),
          ),
          const SizedBox(height: TocoSpace.sm),
          ExchangeFact(Icons.calendar_today_outlined, date),
          ExchangeFact(
            Icons.payments_outlined,
            ExchangeBudget.label(exchange.budgetCents),
          ),
          if (exchange.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                exchange.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (onOpen != null || onAdvance != null) ...[
            const SizedBox(height: TocoSpace.sm),
            const Divider(height: 1),
            const SizedBox(height: TocoSpace.sm),
            TocoActionGrid(
              minColumnWidth: 150,
              children: [
                if (onOpen != null)
                  TocoActionButton(
                    icon: Icons.arrow_forward,
                    label: 'Ver detalle',
                    onPressed: onOpen,
                  ),
                if (onAdvance != null)
                  TocoActionButton(
                    icon: exchange.status == ExchangeStatus.draft
                        ? Icons.how_to_reg_outlined
                        : Icons.lock_outline,
                    onPressed: onAdvance,
                    label: exchange.status == ExchangeStatus.draft
                        ? 'Abrir inscripciones'
                        : 'Cerrar inscripciones',
                  ),
              ],
            ),
          ],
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
