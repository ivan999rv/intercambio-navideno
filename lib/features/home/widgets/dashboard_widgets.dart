import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/detail_action.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../exchanges/models/exchange_budget.dart';
import '../../exchanges/models/gift_exchange.dart';
import '../../groups/models/family_group.dart';
import '../../groups/widgets/group_role_badge.dart';

class HomeGreeting extends StatelessWidget {
  const HomeGreeting({required this.name, required this.today, super.key});

  final String? name;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final formattedDate = MaterialLocalizations.of(context)
        .formatFullDate(today);
    final date = formattedDate[0].toUpperCase() + formattedDate.substring(1);
    final compact =
        MediaQuery.sizeOf(context).width < 390 ||
        MediaQuery.textScalerOf(context).scale(16) > 22 ||
        (name?.runes.length ?? 0) > 32;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          date,
          style: theme.textTheme.labelMedium?.copyWith(
            color: TocoPalette.goldInk,
          ),
        ),
        const SizedBox(height: TocoSpace.xs),
        Semantics(
          header: true,
          child: Text(
            name == null || name!.isEmpty ? '¡Hola!' : '¡Hola, $name!',
            style: compact
                ? theme.textTheme.headlineMedium?.copyWith(fontSize: 28)
                : theme.textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: TocoSpace.xs),
        Text(
          'Qué gusto tenerte aquí.',
          style: theme.textTheme.bodyLarge?.copyWith(color: TocoPalette.muted),
        ),
      ],
    );
  }
}

class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({this.onCreate, this.onJoin, super.key});

  final VoidCallback? onCreate;
  final VoidCallback? onJoin;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final create = _QuickActionCard(
        icon: Icons.group_add_outlined,
        title: 'Crear grupo',
        subtitle: 'Organiza tu intercambio.',
        primary: true,
        onTap: onCreate,
      );
      final join = _QuickActionCard(
        icon: Icons.link,
        title: 'Unirme a un grupo',
        subtitle: 'Tengo una invitación.',
        onTap: onJoin,
      );
      if (HomeColumns.fit(context, constraints.maxWidth)) {
        return HomeColumns(left: create, right: join, matchHeight: true);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          create,
          const SizedBox(height: TocoSpace.sm),
          join,
        ],
      );
    },
  );
}

class HomeColumns extends StatelessWidget {
  const HomeColumns({
    required this.left,
    required this.right,
    this.matchHeight = false,
    super.key,
  });

  final Widget left, right;
  final bool matchHeight;

  static bool fit(BuildContext context, double width) =>
      width >= 640 * (MediaQuery.textScalerOf(context).scale(16) / 16);

  @override
  Widget build(BuildContext context) {
    final row = Row(
      crossAxisAlignment: matchHeight
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: TocoSpace.lg),
        Expanded(child: right),
      ],
    );
    return matchHeight ? IntrinsicHeight(child: row) : row;
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool primary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    final accent = primary ? TocoPalette.cherry : TocoPalette.goldInk;
    final badge = TocoIconBadge(
      icon: icon,
      color: enabled ? accent : TocoPalette.muted,
      background: primary ? TocoPalette.cherrySoft : TocoPalette.goldSoft,
    );
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            color: enabled ? accent : TocoPalette.muted,
          ),
        ),
        const SizedBox(height: TocoSpace.xs),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(color: TocoPalette.muted),
        ),
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      child: WorkspaceCard(
        margin: EdgeInsets.zero,
        onTap: onTap,
        child: Row(
          children: [
            badge,
            const SizedBox(width: TocoSpace.md),
            Expanded(child: copy),
            if (enabled) ...[
              const SizedBox(width: TocoSpace.sm),
              Icon(Icons.arrow_forward, color: accent, size: 18),
            ],
          ],
        ),
      ),
    );
  }
}

class HomeGroupCard extends StatelessWidget {
  const HomeGroupCard({
    required this.group,
    required this.role,
    required this.onOpen,
    super.key,
  });

  final FamilyGroup group;
  final Stream<GroupRole?> role;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return WorkspaceCard(
      onTap: onOpen,
      padding: const EdgeInsets.symmetric(
        horizontal: TocoSpace.lg,
        vertical: TocoSpace.md,
      ),
      child: Row(
        children: [
          const TocoIconBadge(icon: Icons.groups_outlined),
          const SizedBox(width: TocoSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(group.name, style: theme.textTheme.titleMedium),
                if (group.description.isNotEmpty) ...[
                  const SizedBox(height: TocoSpace.xs),
                  Text(
                    group.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: TocoPalette.muted,
                    ),
                  ),
                ],
                StreamBuilder(
                  stream: role,
                  builder: (context, snapshot) => switch (snapshot.data) {
                    final GroupRole current => Padding(
                      padding: const EdgeInsets.only(top: TocoSpace.sm),
                      child: GroupRoleBadge(current),
                    ),
                    null => const SizedBox.shrink(),
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: TocoSpace.sm),
          const Icon(Icons.chevron_right, size: 20),
        ],
      ),
    );
  }
}

class HomeExchangeCard extends StatelessWidget {
  const HomeExchangeCard({
    required this.item,
    required this.today,
    required this.onOpen,
    super.key,
  });

  final UpcomingExchange item;
  final DateTime today;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final exchange = item.exchange;
    final theme = Theme.of(context);
    final date = MaterialLocalizations.of(context)
        .formatFullDate(exchange.date);
    final days = exchange.date.difference(today).inDays;
    final countdown = switch (days) {
      0 => 'Entrega hoy',
      1 => 'Falta 1 día',
      _ => 'Faltan $days días',
    };
    final (statusColor, statusBackground) = switch (exchange.status) {
      ExchangeStatus.drawn || ExchangeStatus.finished => (
        TocoPalette.cherryDeep,
        TocoPalette.cherrySoft,
      ),
      _ => (TocoPalette.goldInk, TocoPalette.goldSoft),
    };
    return WorkspaceCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const TocoIconBadge(
                icon: Icons.card_giftcard_outlined,
                color: TocoPalette.cherry,
                background: TocoPalette.cherrySoft,
              ),
              const SizedBox(width: TocoSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(exchange.name, style: theme.textTheme.titleMedium),
                    const SizedBox(height: TocoSpace.xs),
                    Text(
                      item.groupName,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: TocoPalette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TocoSpace.sm),
              const Icon(Icons.chevron_right, size: 20),
            ],
          ),
          const SizedBox(height: TocoSpace.md),
          const Divider(height: 1),
          const SizedBox(height: TocoSpace.md),
          _ExchangeFact(icon: Icons.calendar_today_outlined, label: date),
          if (exchange.budgetCents case final int budget) ...[
            const SizedBox(height: TocoSpace.xs),
            _ExchangeFact(
              icon: Icons.payments_outlined,
              label: ExchangeBudget.label(budget),
            ),
          ],
          if (exchange.description.isNotEmpty) ...[
            const SizedBox(height: TocoSpace.sm),
            Text(
              exchange.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: TocoPalette.muted,
              ),
            ),
          ],
          const SizedBox(height: TocoSpace.md),
          Wrap(
            spacing: TocoSpace.sm,
            runSpacing: TocoSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TocoStatusBadge(
                exchange.status.label,
                color: statusColor,
                background: statusBackground,
              ),
              if (days >= 0)
                Text(
                  countdown,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: TocoPalette.goldInk,
                  ),
                ),
            ],
          ),
          DetailAction(onPressed: onOpen),
        ],
      ),
    );
  }
}

class _ExchangeFact extends StatelessWidget {
  const _ExchangeFact({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 16, color: TocoPalette.goldInk),
      const SizedBox(width: TocoSpace.sm),
      Expanded(
        child: Text(label, style: Theme.of(context).textTheme.bodySmall),
      ),
    ],
  );
}
