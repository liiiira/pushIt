import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_segmented_control.dart';
import 'package:pushit/core/design_system/widgets/app_switch.dart';
import 'package:pushit/core/design_system/widgets/app_text_field.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/inline_error.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/cubit/feedback_cubit.dart';

/// H6: a problem, an idea or anything else, then Send. Once sent, it
/// thanks the user and closes.
class FeedbackPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        FeedbackCubit(feedback: context.read<FeedbackRepository>()),
    child: const _FeedbackView(),
  );
}

class _FeedbackView extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final cubit = context.read<FeedbackCubit>();
    return BlocListener<FeedbackCubit, FeedbackState>(
      listenWhen: (previous, current) =>
          (current.isSent && !previous.isSent) ||
          (current.failure != null && previous.failure != current.failure),
      listener: (context, state) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              state.isSent
                  ? l10n.settingsFeedbackSent
                  : l10n.settingsFeedbackFailed,
            ),
          ),
        );
        if (state.isSent) context.pop();
      },
      child: Scaffold(
        backgroundColor: colors.bg,
        appBar: AppTopBar(title: l10n.settingsFeedbackTitle),
        body: BlocBuilder<FeedbackCubit, FeedbackState>(
          builder: (context, state) {
            final (label, hint) = switch (state.kind) {
              FeedbackKind.problem => (
                l10n.settingsFeedbackLabelProblem,
                l10n.settingsFeedbackHintProblem,
              ),
              FeedbackKind.idea => (
                l10n.settingsFeedbackLabelIdea,
                l10n.settingsFeedbackHintIdea,
              ),
              FeedbackKind.other => (
                l10n.settingsFeedbackLabelOther,
                l10n.settingsFeedbackHintOther,
              ),
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.screenMargin,
                      AppSpacing.md,
                      AppSpacing.screenMargin,
                      AppSpacing.xl,
                    ),
                    children: [
                      AppSegmentedControl<FeedbackKind>(
                        segments: [
                          AppSegment(
                            value: FeedbackKind.problem,
                            label: l10n.settingsFeedbackProblem,
                          ),
                          AppSegment(
                            value: FeedbackKind.idea,
                            label: l10n.settingsFeedbackIdea,
                          ),
                          AppSegment(
                            value: FeedbackKind.other,
                            label: l10n.settingsFeedbackOther,
                          ),
                        ],
                        selected: state.kind,
                        onChanged: cubit.kindChanged,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      AppTextField(
                        label: label,
                        hint: hint,
                        isMultiline: true,
                        onChanged: cubit.messageChanged,
                        errorText: state.showsEmptyError
                            ? l10n.settingsFeedbackEmpty
                            : null,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppListRow(
                        padding: EdgeInsets.zero,
                        title: l10n.settingsFeedbackDeviceDetails,
                        subtitle: l10n.settingsFeedbackDeviceDetailsBody,
                        trailing: AppSwitch(
                          value: state.includesDeviceDetails,
                          onChanged: (include) =>
                              cubit.deviceDetailsChanged(include: include),
                        ),
                        onTap: () => cubit.deviceDetailsChanged(
                          include: !state.includesDeviceDetails,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        l10n.settingsFeedbackNote,
                        style: context.textStyles.small.copyWith(
                          color: colors.sub,
                        ),
                      ),
                      if (state.failure != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        InlineError(l10n.settingsFeedbackFailed),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screenMargin,
                    AppSpacing.xs,
                    AppSpacing.screenMargin,
                    AppSpacing.xl,
                  ),
                  child: SafeArea(
                    top: false,
                    child: PrimaryButton(
                      label: l10n.settingsFeedbackSend,
                      onPressed: state.isSending ? null : cubit.sendTapped,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
