import 'package:material_ui/material_ui.dart';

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
    final theme = Theme.of(context);
    final date = MaterialLocalizations.of(context)
        .formatFullDate(exchange.date);
    return WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(exchange.name, style: theme.textTheme.titleLarge),
          if (groupName case final name?) Text(name),
          const SizedBox(height: 8),
          Text(date),
          Text(ExchangeBudget.label(exchange.budgetCents)),
          if (exchange.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(exchange.description),
            ),
          const SizedBox(height: 12),
          Text(
            exchange.status.label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.secondary,
            ),
          ),
          if (onOpen != null || onAdvance != null)
            Wrap(
              spacing: 8,
              children: [
                if (onOpen != null)
                  TextButton(
                    onPressed: onOpen,
                    child: const Text('Ver detalle'),
                  ),
                if (onAdvance != null)
                  TextButton(
                    onPressed: onAdvance,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(
                      exchange.status == ExchangeStatus.draft
                          ? 'Abrir inscripciones'
                          : 'Cerrar inscripciones',
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
