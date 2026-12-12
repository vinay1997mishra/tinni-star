import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinnistar/h5/h5_page.dart';
import 'package:tinnistar/infra/backend_api.dart';
import 'package:tinnistar/infra/display_cache.dart';
import 'package:tinnistar/infra/play_billing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every file request carries this app id', () {
    expect(const BackendApi().fileHeaders['x-app-id'], 'tinni');
    expect(BackendApi.appId, 'tinni');
  });

  test('money POSTs get an idempotency key, others stay untouched', () {
    final gift = BackendApi.withIdempotency(
      'POST',
      '/api/gifts/send',
      <String, dynamic>{'amount': 10},
    );
    expect(gift?['idempotency_key'], isNotEmpty);
    expect(gift?['amount'], 10);

    final kept = BackendApi.withIdempotency(
      'POST',
      '/api/games/fruit-party/bet',
      <String, dynamic>{'idempotency_key': 'same-key'},
    );
    expect(kept?['idempotency_key'], 'same-key');

    final read = BackendApi.withIdempotency(
      'GET',
      '/api/gifts/send',
      <String, dynamic>{},
    );
    expect(read?.containsKey('idempotency_key'), isFalse);

    final plain = BackendApi.withIdempotency(
      'POST',
      '/api/rooms/1/messages',
      <String, dynamic>{'text': 'hi'},
    );
    expect(plain?.containsKey('idempotency_key'), isFalse);
  });

  test('H5 forced app cannot be overridden by caller params', () {
    final query = H5Urls.forcedQuery(
      extra: <String, String>{'app': 'other', 'room': 'r1'},
      forced: <String, String>{'app': BackendApi.appId},
    );
    expect(query['app'], 'tinni');
    expect(query['room'], 'r1');
  });

  test('offer product id is the one-time offer', () {
    expect(PlayBillingService.offerProductId, 'ludo_one_time_offer');
  });

  test('display cache keeps name/DP, strips money and id, no expiry', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final cache = DisplayCache();
    cache.bindSession('user-a');
    await cache.saveFromServer(<String, dynamic>{
      'displayName': 'Asha',
      'dpMediaKey': 'users/a/dp/1.jpg',
      'coins': 5000,
      'diamonds': 7,
      'id': '123',
      'settings': <String, dynamic>{'language': 'Hindi', 'token': 'secret'},
    });
    final saved = await cache.read('profile');
    expect(saved?['displayName'], 'Asha');
    expect(saved?['dpMediaKey'], 'users/a/dp/1.jpg');
    expect(saved?.containsKey('coins'), isFalse);
    expect(saved?.containsKey('diamonds'), isFalse);
    expect(saved?.containsKey('id'), isFalse);
    expect(
      (saved?['settings'] as Map<String, dynamic>).containsKey('token'),
      isFalse,
    );

    // Logout: access band, data delete nahi. Dusra user purana nahi dekhta.
    cache.unbindSession();
    expect(await cache.read('profile'), isNull);
    cache.bindSession('user-b');
    expect(await cache.read('profile'), isNull);
    // Wahi user wapas: saved data turant milta hai.
    cache.bindSession('user-a');
    expect((await cache.read('profile'))?['displayName'], 'Asha');
  });
}
