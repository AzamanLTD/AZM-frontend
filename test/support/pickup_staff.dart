import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';

class PickupStaff extends AuthProvider {
  PickupStaff() {
    select('7');
  }

  @override
  User? user;
  @override
  bool get isAuthenticated => user != null;
  @override
  bool sessionUnconfirmed = false;

  void select(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': 'worker',
            'role': 'USER',
            'token': 'session',
          });
    notifyListeners();
  }
}
