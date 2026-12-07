import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/logic/services/device_token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('remembers and forgets the registered device token', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = await SharedPreferences.getInstance();
    final store = DeviceTokenStore(preferences);

    expect(store.read(), isNull);

    await store.write('fid-1');
    expect(store.read(), 'fid-1');

    await store.clear();
    expect(store.read(), isNull);
  });
}
