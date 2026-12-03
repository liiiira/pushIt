import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

/// `docs/api/examples/me.json`
User userFromJson(JsonMap json) => User(
  id: json.string('id'),
  name: json.string('name'),
  email: json.string('email'),
  isEmailVerified: json.boolean('is_email_verified'),
);

/// `docs/api/examples/auth_refresh.json`, and the tokens of
/// `auth_tokens.json`.
AuthTokens tokensFromJson(JsonMap json) =>
    AuthTokens(access: json.string('access'), refresh: json.string('refresh'));
