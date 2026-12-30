import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/plus/home_route.dart';
import 'package:moonfin/util/image_file_service.dart';
import 'package:moonfin/util/platform_detection.dart';

void main() {
  const picture = 'http://100.1.2.3:8096/Items/1/Images/Primary?tag=a';
  setUp(() => PlatformDetection.setTvMode(true));
  tearDown(() => PlatformDetection.setTvMode(false));

  late DateTime now;
  late int proofs;
  late bool homeUp;
  late List<String> fetched;

  PlusHomeRoute route() => PlusHomeRoute(
    host: () => '100.1.2.3',
    now: () => now,
    client: MockClient((q) async {
      if (q.url.host == '10.0.0.5') {
        proofs++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (!homeUp) throw http.ClientException('no route');
      }
      return q.url.path == '/plus/home' ? http.Response('{"ips":["10.0.0.5"]}', 200) : http.Response('{"Id":"me"}', 200);
    }),
  );

  BoundedImageFileService pictures(PlusHomeRoute? r) => BoundedImageFileService(
    MockClient((q) async {
      fetched.add(q.url.host);
      if (q.url.host == '10.0.0.5' && !homeUp) throw http.ClientException('no route');
      return http.Response('x', 200);
    }),
    route: r,
  );

  setUp(() {
    now = DateTime(2026, 12, 30, 9);
    proofs = 0;
    homeUp = true;
    fetched = [];
  });

  test('at home a picture comes over the home network, anywhere else as before', () async {
    final r = route(), service = pictures(r);
    expect((await service.get(picture)).statusCode, 200);
    expect(fetched, ['100.1.2.3']);
    // That first one already set off the check of the home address.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await service.get(picture);
    await service.get('http://image.tmdb.org/t/p/w342/x.jpg');
    expect(fetched, ['100.1.2.3', '10.0.0.5', 'image.tmdb.org']);
    fetched.clear();
    await pictures(null).get(picture);
    expect(fetched, ['100.1.2.3']);
  });

  test('a picture that fails at home comes the old way at once, and so do the next ones', () async {
    final r = route(), service = pictures(r);
    await r.look();
    homeUp = false;
    expect((await service.get(picture)).statusCode, 200);
    expect(fetched, ['10.0.0.5', '100.1.2.3']);
    fetched.clear();
    await service.get(picture);
    expect(fetched, ['100.1.2.3']);
  });

  test('a screen full of pictures after a sleep asks once whether the address still holds', () async {
    final r = route(), service = pictures(r);
    await r.look();
    await pumpEventQueue();
    now = now.add(const Duration(hours: 9));
    // The regular check goes out too, so its questions are not counted here.
    proofs = 0;
    await Future.wait([for (var i = 0; i < 20; i++) service.get('$picture$i')]);
    expect(fetched.toSet(), {'10.0.0.5'});
    expect(proofs, lessThanOrEqualTo(2));
  });

  test('while the address does not answer, the pictures do not each wait for it', () async {
    final r = route(), service = pictures(r);
    await r.look();
    now = now.add(const Duration(hours: 9));
    homeUp = false;
    await service.get(picture);
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    proofs = 0;
    await Future.wait([for (var i = 0; i < 20; i++) service.get('$picture$i')]);
    expect(proofs, 0);
    expect(fetched.toSet(), {'100.1.2.3'});
  });
}
