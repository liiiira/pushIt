import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/presentation/cubit/plans_cubit.dart';
import 'package:pushit/features/plans/presentation/views/plans_view.dart';

/// H2.
class PlansPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        PlansCubit(subscription: context.read<SubscriptionRepository>())
          ..started(),
    child: const PlansView(),
  );
}
