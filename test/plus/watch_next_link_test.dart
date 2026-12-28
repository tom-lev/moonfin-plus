import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/services/deep_link_service.dart';

void main() {
  // The link WatchNextPublisher.kt puts on a Google TV entry (Android's Uri.Builder encodes the address).
  test('a Google TV entry opens its item', () {
    final route = DeepLinkService.routeForDeepLink(
      Uri.parse('moonfin://item?id=abc123&serverId=http%3A%2F%2F100.1.2.3%3A8096'),
    );
    expect(route, startsWith('/item/abc123?'));
    expect(Uri.parse(route!).queryParameters['serverId'], 'http://100.1.2.3:8096');
  });
}
