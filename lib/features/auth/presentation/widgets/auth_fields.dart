import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/widgets/app_text_field.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/features/auth/domain/auth_validators.dart';
import 'package:pushit/features/auth/presentation/widgets/auth_labels.dart';

/// The email field of A5, A6 and A8.
class EmailField extends StatelessWidget {
  const new({
    required this.onChanged,
    required this.error,
    this.onSubmitted,
    this.textInputAction = TextInputAction.next,
    super.key,
  });

  final ValueChanged<String> onChanged;
  final EmailError? error;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction textInputAction;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = this.error;
    return AppTextField(
      label: l10n.authEmailLabel,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      errorText: error == null ? null : l10n.emailErrorText(error),
      keyboardType: TextInputType.emailAddress,
      textInputAction: textInputAction,
      autofillHints: const [AutofillHints.email],
    );
  }
}

/// The password field of A5 (the current password) and A6 ([isNew]).
class PasswordField extends StatelessWidget {
  const new({
    required this.onChanged,
    required this.error,
    this.isNew = false,
    this.onSubmitted,
    super.key,
  });

  final ValueChanged<String> onChanged;
  final PasswordError? error;

  /// A new password: shows the length hint and asks autofill for a new one.
  final bool isNew;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = this.error;
    return AppTextField(
      label: l10n.authPasswordLabel,
      hint: isNew ? l10n.authPasswordHint(minPasswordLength) : null,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      errorText: error == null
          ? null
          : l10n.passwordErrorText(error, isNew: isNew),
      isObscured: true,
      textInputAction: TextInputAction.done,
      autofillHints: [
        if (isNew) AutofillHints.newPassword else AutofillHints.password,
      ],
    );
  }
}
