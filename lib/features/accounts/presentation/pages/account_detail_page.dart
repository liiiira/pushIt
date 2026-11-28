import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/cubit/account_detail_cubit.dart';
import 'package:pushit/features/accounts/presentation/views/account_detail_view.dart';

/// C4.
class AccountDetailPage extends StatelessWidget {
  const new({required this.accountId, super.key});

  final String accountId;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => AccountDetailCubit(
      accountId: accountId,
      accounts: context.read<AccountsRepository>(),
      posts: context.read<PostsRepository>(),
      clock: context.read<Clock>(),
    )..started(),
    child: const AccountDetailView(),
  );
}
