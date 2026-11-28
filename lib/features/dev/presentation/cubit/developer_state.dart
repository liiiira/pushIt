part of 'developer_cubit.dart';

final class DeveloperState extends Equatable {
  const new({this.isSignedIn = false, this.locationToOpen});

  /// Skip to signed in is done: the view goes home.
  final bool isSignedIn;

  /// Where to go after a simulation (G2); set for one emission.
  final String? locationToOpen;

  @override
  List<Object?> get props => [isSignedIn, locationToOpen];
}
