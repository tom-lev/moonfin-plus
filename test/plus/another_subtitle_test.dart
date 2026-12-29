import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/plus/another_subtitle.dart';

void main() {
  Map<String, dynamic> track({bool external = true, String codec = 'subrip', String language = 'heb'}) =>
      {'Type': 'Subtitle', 'Index': 3, 'IsExternal': external, 'Codec': codec, 'Language': language};

  test('only a Hebrew or English text file beside the video can be replaced', () {
    expect(plusReplaceableSubtitle(track()), isTrue);
    expect(plusReplaceableSubtitle(track(language: 'eng', codec: 'srt')), isTrue);
    expect(plusReplaceableSubtitle(track(external: false)), isFalse);
    expect(plusReplaceableSubtitle(track(codec: 'pgssub')), isFalse);
    expect(plusReplaceableSubtitle(track(language: 'fre')), isFalse);
    expect(plusReplaceableSubtitle(null), isFalse);
  });
}
