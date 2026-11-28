import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/cubit/add_account_cubit.dart';
import 'package:pushit/features/accounts/presentation/views/add_account_view.dart';

/// C2, with its sheets C3 and C6.
class AddAccountPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => AddAccountCubit(
      accounts: context.read<AccountsRepository>(),
      subscription: context.read<SubscriptionRepository>(),
    )..started(),
    child: const AddAccountView(),
  );
}
