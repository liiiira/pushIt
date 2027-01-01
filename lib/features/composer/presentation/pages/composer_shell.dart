import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';

/// Provides one [ComposerCubit] to every `/compose/*` screen.
class ComposerShell extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => ComposerCubit(
      media: context.read<MediaRepository>(),
      connectivity: context.read<ConnectivityRepository>(),
      posts: context.read<PostsRepository>(),
      accounts: context.read<AccountsRepository>(),
      subscription: context.read<SubscriptionRepository>(),
    )..started(),
    child: _SaveWhenHidden(child: child),
  );
}

/// Tells the composer when the app goes to the background.
class _SaveWhenHidden extends StatefulWidget {
  const new({required this.child});

  final Widget child;

  @override
  State<_SaveWhenHidden> createState() => _SaveWhenHiddenState();
}

class _SaveWhenHiddenState extends State<_SaveWhenHidden> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: context.read<ComposerCubit>().appHidden,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
