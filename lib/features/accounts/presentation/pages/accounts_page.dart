import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/cubit/accounts_cubit.dart';
import 'package:pushit/features/accounts/presentation/views/accounts_view.dart';

/// The Accounts tab (C1).
class AccountsPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => AccountsCubit(
      accounts: context.read<AccountsRepository>(),
      posts: context.read<PostsRepository>(),
      subscription: context.read<SubscriptionRepository>(),
      clock: context.read<Clock>(),
    )..started(),
    child: const AccountsView(),
  );
}
