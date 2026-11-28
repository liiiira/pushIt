import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:pushit/features/settings/presentation/views/settings_view.dart';

/// H1, with H7.
class SettingsPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => SettingsCubit(
      auth: context.read<AuthRepository>(),
      subscription: context.read<SubscriptionRepository>(),
    )..started(),
    child: const SettingsView(),
  );
}
