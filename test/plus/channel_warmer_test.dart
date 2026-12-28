import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/viewmodels/live_tv_guide_view_model.dart';
import 'package:moonfin/plus/channel_warmer.dart';

GuideChannel _channel(String id) => GuideChannel(id: id, name: id, number: id, rawData: const {});

void main() {
  test('only the channel the board stops on is started, once', () {
    fakeAsync((async) {
      final started = <String>[];
      final warmer = PlusChannelWarmer(start: (c) async => started.add(c.id));
      void stand(String id, {bool visible = true}) => warmer.stand(_channel(id), visible: () => visible);

      stand('1');
      async.elapse(const Duration(milliseconds: 200));
      stand('2');
      async.elapse(const Duration(milliseconds: 300));
      stand('2');
      async.elapse(const Duration(seconds: 2));
      stand('2');
      async.elapse(const Duration(seconds: 2));
      expect(started, ['2']);

      stand('3', visible: false);
      async.elapse(const Duration(seconds: 2));
      expect(started, ['2'], reason: 'the player covers the board');

      stand('4');
      warmer.dispose();
      async.elapse(const Duration(seconds: 2));
      expect(started, ['2']);
    });
  });
}
