import 'package:equatable/equatable.dart';

/// The token pair the API issues at sign-in (docs/API.md §4.1).
///
/// [access] goes with every request and lasts minutes; [refresh] gets a new
/// pair and is replaced each time it is used.
final class AuthTokens extends Equatable {
  const new({required this.access, required this.refresh});

  final String access;
  final String refresh;

  @override
  List<Object?> get props => [access, refresh];
}
