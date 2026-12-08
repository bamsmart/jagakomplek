import 'package:flutter/widgets.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// The complex this phone is working with. Creating a new complex swaps the
/// repository, and the app rebuilds its router for it.
class AppSession extends ChangeNotifier {
  AppSession(this._repository);

  KomplekRepository _repository;
  AppRoute _initialRoute = AppRoute.wargaHome;

  /// Code from a `/gabung/KODE` link opened before the join screen showed.
  String? pendingInviteCode;

  KomplekRepository get repository => _repository;
  AppRoute get initialRoute => _initialRoute;

  void openComplex(
    KomplekRepository repository, {
    AppRoute initialRoute = AppRoute.pengurusDashboard,
  }) {
    if (identical(repository, _repository)) return;
    _repository = repository;
    _initialRoute = initialRoute;
    notifyListeners();
  }
}

class AppSessionScope extends InheritedWidget {
  const AppSessionScope({
    super.key,
    required this.session,
    required super.child,
  });

  final AppSession session;

  static AppSession? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSessionScope>()?.session;

  @override
  bool updateShouldNotify(AppSessionScope oldWidget) =>
      session != oldWidget.session;
}
