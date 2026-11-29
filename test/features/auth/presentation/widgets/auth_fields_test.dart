import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/widgets/app_text_field.dart';
import 'package:pushit/features/auth/domain/auth_validators.dart';
import 'package:pushit/features/auth/presentation/widgets/auth_fields.dart';

import '../../../../helpers/helpers.dart';

void main() {
  AppTextField fieldOf(WidgetTester tester) =>
      tester.widget<AppTextField>(find.byType(AppTextField));

  group('EmailField', () {
    testWidgets('asks for an email and says what is wrong with it', (
      tester,
    ) async {
      await tester.pumpApp(
        Scaffold(
          body: EmailField(onChanged: (_) {}, error: EmailError.empty),
        ),
      );

      final field = fieldOf(tester);
      expect(field.label, 'Email');
      expect(field.keyboardType, TextInputType.emailAddress);
      expect(field.autofillHints, [AutofillHints.email]);
      expect(field.textInputAction, TextInputAction.next);
      expect(field.errorText, 'Enter your email.');
    });

    testWidgets('has no error text when the email is fine', (tester) async {
      await tester.pumpApp(
        Scaffold(
          body: EmailField(
            onChanged: (_) {},
            error: null,
            textInputAction: TextInputAction.send,
          ),
        ),
      );

      expect(fieldOf(tester).errorText, isNull);
      expect(fieldOf(tester).textInputAction, TextInputAction.send);
    });
  });

  group('PasswordField', () {
    testWidgets('A5: the current password, hidden, with no hint', (
      tester,
    ) async {
      await tester.pumpApp(
        Scaffold(
          body: PasswordField(onChanged: (_) {}, error: PasswordError.empty),
        ),
      );

      final field = fieldOf(tester);
      expect(field.label, 'Password');
      expect(field.isObscured, isTrue);
      expect(field.hint, isNull);
      expect(field.autofillHints, [AutofillHints.password]);
      expect(field.errorText, 'Enter your password.');
    });

    testWidgets('A6: a new password, with the length hint', (tester) async {
      await tester.pumpApp(
        Scaffold(
          body: PasswordField(
            onChanged: (_) {},
            error: PasswordError.empty,
            isNew: true,
          ),
        ),
      );

      final field = fieldOf(tester);
      expect(field.hint, 'At least $minPasswordLength characters');
      expect(field.autofillHints, [AutofillHints.newPassword]);
      expect(field.errorText, 'Enter a password.');
    });
  });
}
