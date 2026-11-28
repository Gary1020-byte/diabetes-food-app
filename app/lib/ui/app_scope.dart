/// The scope that provides the [AppState] to the widget tree.
library;

import 'package:flutter/widgets.dart';

import 'app_state.dart';

/// Provides the [AppState] to the widgets below it.
class AppScope extends InheritedNotifier<AppState> {
  /// Creates an [AppScope].
  const AppScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  /// The state of the closest scope.
  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing from the widget tree');
    return scope!.notifier!;
  }

  /// The state of the closest scope (without listening to its changes).
  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing from the widget tree');
    return scope!.notifier!;
  }
}
