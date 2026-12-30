import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/plus/home_route.dart';
import 'package:moonfin/util/platform_detection.dart';

void main() {
  const away = 'http://100.1.2.3:8096/videos/x/live.m3u8?api_key=k&u=100.1.2.3';
  const home = 'http://10.0.0.5:8096/videos/x/live.m3u8?api_key=k&u=100.1.2.3';

  setUp(() => PlatformDetection.setTvMode(true));
  tearDown(() => PlatformDetection.setTvMode(false));

  PlusHomeRoute route({required String homeId, DateTime Function()? now}) => PlusHomeRoute(
    host: () => '100.1.2.3',
    now: now,
    client: MockClient((r) async => switch ((r.url.host, r.url.path)) {
      ('100.1.2.3', '/System/Info/Public') => http.Response('{"Id":"me"}', 200),
      ('100.1.2.3', '/plus/home') => http.Response('{"ips":["10.0.0.9","10.0.0.5"]}', 200),
      ('10.0.0.5', '/System/Info/Public') => http.Response('{"Id":"$homeId"}', 200),
      _ => http.Response('', 404),
    }),
  );

  test('the video goes over the home address once it proved to be the same server', () async {
    final r = route(homeId: 'me');
    expect(r.address(away), away);
    await r.look();
    await pumpEventQueue();
    expect(r.address(away), home);
    expect(r.isHome(home), isTrue);
    expect(r.address('http://other:8096/x'), 'http://other:8096/x');
    expect(r.address('https://100.1.2.3/x'), 'https://100.1.2.3/x');
  });

  test('another server at that address is never used', () async {
    final r = route(homeId: 'someone else');
    await r.look();
    expect(r.address(away), away);
  });

  test('a failure sends the next attempt the old way, and an old answer is not trusted', () async {
    var now = DateTime(2026, 12, 28, 22);
    final r = route(homeId: 'me', now: () => now);
    await r.look();
    expect(r.address(away), home);
    r.failed();
    expect(r.address(away), away);
    now = now.add(const Duration(minutes: 16));
    await r.look();
    expect(r.address(away), home);
    now = now.add(const Duration(minutes: 9));
    expect(r.address(away), away);
  });

  test('after a sleep the film itself makes sure of the old address, quickly', () async {
    var now = DateTime(2026, 12, 30, 9);
    var up = true;
    final r = PlusHomeRoute(
      host: () => '100.1.2.3',
      now: () => now,
      client: MockClient((q) async {
        if (q.url.host == '10.0.0.5' && !up) await Future<void>.delayed(const Duration(seconds: 2));
        return q.url.path == '/plus/home' ? http.Response('{"ips":["10.0.0.5"]}', 200) : http.Response('{"Id":"me"}', 200);
      }),
    );
    expect(await r.addressNow(away), away); // never proved yet: no waiting
    await r.look();
    await pumpEventQueue();
    now = now.add(const Duration(hours: 9));
    expect(await r.addressNow(away), home);
    now = now.add(const Duration(hours: 9));
    up = false;
    final wait = Stopwatch()..start();
    expect(await r.addressNow(away), away);
    expect(wait.elapsedMilliseconds, lessThan(1500));
    up = true;
    r.failed();
    expect(await r.addressNow(away), away); // playing from there just failed
  });

  test('while nothing is known it asks again after seconds, not minutes', () async {
    var now = DateTime(2026, 12, 30, 9);
    var asked = 0, up = false;
    final r = PlusHomeRoute(
      host: () => '100.1.2.3',
      now: () => now,
      client: MockClient((q) async {
        asked++;
        if (!up) throw http.ClientException('network is down');
        return q.url.path == '/plus/home' ? http.Response('{"ips":["10.0.0.5"]}', 200) : http.Response('{"Id":"me"}', 200);
      }),
    );
    await r.look();
    final first = asked;
    await r.look();
    expect(asked, first);
    up = true;
    now = now.add(const Duration(seconds: 6));
    await r.look();
    expect(r.address(away), home);
  });
}
