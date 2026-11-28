import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/cubit/notification_settings_cubit.dart';
import 'package:pushit/features/settings/presentation/views/notification_settings_view.dart';

/// H4.
class NotificationSettingsPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => NotificationSettingsCubit(
      settings: context.read<NotificationSettingsRepository>(),
    )..started(),
    child: const NotificationSettingsView(),
  );
}
