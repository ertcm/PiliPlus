import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/pages/tv/segment_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('persisted drafts retain milliseconds and category without trusting storage', () {
    final d = SegmentDraft(355)..end = 4777;
    final restored = SegmentDraft.restore(d.record)!;
    expect(restored.record, d.record);
    expect(SegmentDraft.restore([0, 2, 'invalid', 'skip']), isNull);
    expect(SegmentDraft.restore(['0', 1]), isNull);
    expect(SegmentDraft.restore([-1, 1, 'sponsor', 'skip']), isNull);
  });
  test('video sync accepts canonical ids and links only', () {
    const id = 'Abc123-x_YZ';
    for (final s in [
      id,
      'https://www.youtube.com/watch?v=$id&t=19',
      'youtu.be/$id',
      'https://youtube.com/shorts/$id',
    ]) {
      expect(tvYoutubeId(s), id);
    }
    expect(tvYoutubeId('https://notyoutube.com/watch?v=$id'), isNull);
    expect(tvYoutubeId('short'), isNull);
  });
  test('millisecond timecode round trips without floating point loss', () {
    for (final value in [0, 1, 2300, 60001, 3600003, 85021523]) {
      expect(parseMarkTime(markTime(value)), value);
    }
    expect(parseMarkTime('1：23.4'), 83400);
    expect(parseMarkTime('66.01'), 66010);
    for (final bad in ['', '12:60', '1.1234', 'NaN', '-1', '2:xx']) {
      expect(parseMarkTime(bad), isNull);
    }
  });
  test('normal range, backwards time, boundary adjustment and wire units', () {
    final draft = SegmentDraft(1250)..end = 2000;
    expect(draft.invalid(2000), isNull);
    expect(draft.toPost().segment.first, 1.25);
    expect(draft.toPost().segment.second, 2);
    draft.mark(false, 900, 3000);
    expect(draft.invalid(3000), isNotNull);
    draft.mark(false, 4000, 3000);
    expect(draft.end, 3000);
    expect(draft.invalid(2000), isNotNull);
  });
  test('point and full marks do not lose the original range', () {
    final draft = SegmentDraft(500)
      ..end = 900
      ..classify(SegmentType.poi_highlight);
    expect(draft.range, (500, 500));
    expect(draft.action, ActionType.poi);
    draft.classify(SegmentType.exclusive_access);
    expect(draft.range, (0, 0));
    expect(draft.action, ActionType.full);
    draft.classify(SegmentType.intro);
    expect(draft.range, (500, 900));
    expect(draft.action, ActionType.skip);
    draft.action = ActionType.full;
    expect(draft.invalid(1000), isNotNull);
  });
  test('batches reject empty, unfinished and duplicate segments', () {
    final one = SegmentDraft(0)..end = 900;
    final two = SegmentDraft(1000);
    expect(validateBatch([], 3000), isNotNull);
    expect(validateBatch([one, two], 3000), isNotNull);
    expect(validateBatch([one, one], 3000), isNotNull);
    two.end = 1900;
    expect(validateBatch([one, two], 3000), isNull);
  });
  test('normalizes API roots and permits an offline loopback fixture', () {
    expect(
      normalizeBlockServer(' https://bsb.prts.cc/api/ '),
      'https://bsb.prts.cc',
    );
    expect(
      normalizeBlockServer('http://127.0.0.1:18764'),
      'http://127.0.0.1:18764',
    );
    for (final bad in [
      'http://example.org',
      'abc',
      'https://user@host',
      'https://example.com?x=1',
      'https://example.com#id',
      'file:///tmp',
      'https://bad host',
    ]) {
      expect(normalizeBlockServer(bad), isNull);
    }
  });
}
