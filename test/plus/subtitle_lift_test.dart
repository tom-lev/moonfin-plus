import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/plus/subtitle_lift.dart';

void main() {
  test('subtitles stand above the controls, and at their own place without them', () {
    expect(plusSubtitleOffset(0.08, controls: 0, screen: 540), 0.08);
    expect(plusSubtitleOffset(0.08, controls: 90, screen: 0), 0.08);
    expect(plusSubtitleOffset(0.08, controls: 108, screen: 540), closeTo(0.215, 1e-9));
    expect(plusSubtitleOffset(0.4, controls: 108, screen: 540), 0.4, reason: 'already above them');
    expect(plusSubtitleOffset(0.08, controls: 500, screen: 540), 0.5);
  });
}
