import 'dart:convert';

import 'package:PiliPlus/grpc/bilibili/im/type.pb.dart' show MsgType;
import 'package:PiliPlus/pages/tv/im_content.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart' as im;
import 'package:PiliPlus/pages/tv/inbox.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:flutter_test/flutter_test.dart';

TvMessage card(
  MsgType kind,
  Map<String, dynamic> payload, {
  bool withdrawn = false,
}) => TvMessage.parse(kind.value, jsonEncode(payload), withdrawn: withdrawn);
void main() {
  test('message confirmation describes the field and both values and leaves the original unmodified', () {
    final original = im.Setting(
      redirect: im.SettingRedirect(
        title: '谁可以发评论',
        selectedSummary: '所有人',
        windowSelect: im.redirectWindowSelect(
          item: [
            im.SelectItem(text: '我关注的人', itemType: 1),
            im.SelectItem(text: '所有人', selected: true, itemType: 2),
          ],
        ),
      ),
    );
    const page = '防骚扰和互动人群设置';
    expect(tvImChange(original, pageTitle: page, selected: 1), isNull);
    expect(tvImChange(original, pageTitle: page, selected: -1), isNull);
    final update = tvImChange(original, pageTitle: page, selected: 0)!;
    expect(update.description, '谁可以发评论\n所有人  →  我关注的人');
    expect(update.value.redirect.selectedSummary, '我关注的人');
    expect(update.value.redirect.windowSelect.item.last.selected, isFalse);
    expect(original.redirect.selectedSummary, '所有人');
    expect(original.redirect.windowSelect.item.last.selected, isTrue);
    final toggle = im.Setting(
      switch_1: im.SettingSwitch(title: '消息提醒', switchOn: true),
    );
    final switched = tvImChange(toggle, pageTitle: '消息设置')!;
    expect(switched.description, '消息提醒\n开  →  关');
    expect(switched.value.switch_1.switchOn, isFalse);
    expect(toggle.switch_1.switchOn, isTrue);
  });
  test(
    'an IM text never loads image or video fields that look like attachments',
    () {
      const user = '你好[捂脸] https://i0.hdslb.com/bfs/a.jpg';
      final text = card(.EN_MSG_TYPE_TEXT, {
        'content': user,
        'title': 'other',
        'url': 'https://example.com',
        'bvid': IdUtils.av2bv(123),
      });
      expect(text.text, user);
      expect(text.bvid, isNull);
      expect(text.photo, isNull);
      expect(text.cover, isNull);
    },
  );
  test(
    'an unsent, recalled or expired message cannot reopen its attachment',
    () {
      final payload = {
        'title': '隐藏',
        'id': 123,
        'cover': '//i1.hdslb.com/bfs/sample.png',
      };
      for (final msg in [
        card(.EN_MSG_TYPE_VIDEO_CARD, payload, withdrawn: true),
        card(.EN_MSG_TYPE_DRAW_BACK, payload),
        card(.EN_MSG_TYPE_VIDEO_CARD, {...payload, 'times': 0}),
      ]) {
        expect(msg.text, isNot(contains('隐藏')));
        expect(msg.cover, isNull);
        expect(msg.bvid, isNull);
      }
    },
  );
  test('pictures and custom faces only load Bilibili media', () {
    for (final kind in [
      MsgType.EN_MSG_TYPE_PIC,
      MsgType.EN_MSG_TYPE_CUSTOM_FACE,
    ]) {
      for (final url in [
        '//i1.hdslb.com/bfs/a.webp',
        'http://i1.hdslb.com/bfs/a.webp',
        'i1.hdslb.com/bfs/a.webp',
      ]) {
        expect(
          card(kind, {'url': url}).photo,
          'https://i1.hdslb.com/bfs/a.webp',
        );
      }
      for (final url in [
        'file:///tmp/a',
        'https://example.com/i0.hdslb.com/a',
        'https://i0.hdslb.com.fake.invalid/a',
        'https://anything@i0.hdslb.com/a',
        '//i0.hdslb.com:1234/a',
        'http://localhost/a',
        'https://notbiliimg.com/a',
        42,
        null,
      ]) {
        expect(card(kind, {'url': url}).photo, isNull);
      }
    }
    final p = card(.EN_MSG_TYPE_PICTURE_CARD, {
      'pic_url': 'https://i.biliimg.com/a.jpg',
    });
    expect(p.text, '[图片]');
    expect(p.photo, 'https://i.biliimg.com/a.jpg');
  });
  test(
    'video, article, live and PGC cards expose TV actions and keep captions',
    () {
      final bv = IdUtils.av2bv(123);
      final movie = card(.EN_MSG_TYPE_VIDEO_CARD, {
        'title': '视频',
        'bvid': bv,
        'attach_msg': {'content': '给你看'},
      });
      expect(movie.text, '视频\n给你看');
      expect(movie.bvid, bv);
      final share = card(.EN_MSG_TYPE_SHARE_V2, {
        'source': 5,
        'id': '123',
        'title': '视频',
      });
      expect(share.bvid, bv);
      expect(
        card(.EN_MSG_TYPE_SHARE_V2, {'source': 6, 'id': 524}).article,
        524,
      );
      expect(card(.EN_MSG_TYPE_ARTICLE_CARD, {'rid': '521'}).article, 521);
      expect(
        card(.EN_MSG_TYPE_COMMON_SHARE_CARD, {
          'source': '直播',
          'sourceID': '358',
        }).live,
        358,
      );
      expect(card(.EN_MSG_TYPE_SHARE_V2, {'source': 16, 'id': 221}).ep, 221);
    },
  );
  test(
    'malformed or multi part tips do not break the rest of the conversation',
    () {
      expect(TvMessage.parse(999, 'null').text, contains('不支持'));
      expect(TvMessage.parse(1, '[').text, contains('不支持'));
      final tip = card(.EN_MSG_TYPE_TIP_MESSAGE, {
        'content': jsonEncode([
          {'text': '甲'},
          null,
          {'text': '乙'},
        ]),
      });
      expect(tip.text, '甲\n乙');
      expect(
        card(.EN_MSG_TYPE_VIDEO_CARD, {
          'id': '9999999999999999999999999999',
        }).bvid,
        isNull,
      );
    },
  );
  test(
    'links are normalized before the player converts a BV back to an AV',
    () {
      final bv = IdUtils.av2bv(654321);
      expect(IdUtils.videoLink('https://www.bilibili.com/video/av654321'), bv);
      expect(IdUtils.videoLink('bilibili://video/bv${bv.substring(2)}'), bv);
      expect(IdUtils.videoId('BV1000000000'), isNull);
      expect(IdUtils.videoId(null, aid: 0), isNull);
      expect(IdUtils.videoId(null, aid: IdUtils.MAX_AID), isNull);
      expect(IdUtils.videoLink('av999999999999999999999999999'), isNull);
      expect(IdUtils.videoId('BV1000000000', aid: 654321), bv);
    },
  );
  test('timestamps in seconds, milliseconds and microseconds agree', () {
    const seconds = 1670000000;
    expect(tvMessageDate(seconds), hasLength(16));
    expect(tvMessageDate(seconds * 1000), tvMessageDate(seconds));
    expect(tvMessageDate(seconds * 1000000), tvMessageDate(seconds));
    for (final n in [0, -1, null, 0x7fffffffffffffff]) {
      expect(tvMessageDate(n), isEmpty);
    }
  });
}
