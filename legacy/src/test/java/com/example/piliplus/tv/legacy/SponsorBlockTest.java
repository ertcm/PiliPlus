package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;

public final class SponsorBlockTest {
    private static JSONObject mark(String kind, String action, double start, double end, String id) throws Exception {
        return new JSONObject().put("category", kind).put("actionType", action).put("cid", 42)
                .put("segment", new JSONArray().put(start).put(end)).put("UUID", id);
    }

    private static SponsorBlock build(int mode, JSONObject... items) {
        int[] settings = new int[SponsorBlock.KEYS.length];
        Arrays.fill(settings, mode);
        return new SponsorBlock(SponsorBlock.parse(new JSONArray(Arrays.asList(items)), 42), settings);
    }

    @Test public void onlyReuseRecentMarksForTheExactPartAndWithinFiveMinutes() throws Exception {
        SponsorBlock.Recent recent = new SponsorBlock.Recent();
        SponsorBlock first = build(SponsorBlock.ONCE, mark("sponsor", "skip", 5, 17, "first"));
        String key = "BV1234567890/42";
        recent.remember(key, first.marks, 100);
        assertEquals(1, recent.get(key, 300099).size());
        assertNull(recent.get(key, 300100));
        recent.remember(key, first.marks, 100);
        assertNull(recent.get("BV1234567890/43", 101));
        assertNull(recent.get(key, 102));
        recent.remember(key, first.marks, 200);
        assertNull(recent.get("BV1234567891/42", 201));
        recent.remember(key, first.marks, 300);
        assertNull(recent.get(key, 299));
    }

    @Test public void emptyReplyAndPrivacyChangesDropTemporaryMarks() throws Exception {
        SponsorBlock.Recent recent = new SponsorBlock.Recent();
        SponsorBlock first = build(SponsorBlock.ALWAYS, mark("intro", "skip", 5, 17, "first"));
        recent.remember("part", first.marks, 0);
        first.marks.clear();
        assertEquals(1, recent.get("part", 1).size());
        assertThrows(UnsupportedOperationException.class, () -> recent.get("part", 1).clear());
        recent.remember("part", Collections.emptyList(), 2);
        assertNull(recent.get("part", 3));
        first = build(SponsorBlock.ONCE, mark("sponsor", "skip", 5, 17, "later"));
        recent.remember("part", first.marks, 4);
        recent.clear();
        assertNull(recent.get("part", 5));
    }

    @Test public void parsesDurationsAndIgnoresWrongPartOrMalformedMarks() throws Exception {
        JSONObject first = mark("intro", "skip", 1.234, 2, "a");
        JSONArray input = new JSONArray()
                .put(mark("sponsor", "skip", 7, 8, "b").put("cid", "42"))
                .put(first).put(first)
                .put(mark("unknown", "skip", 5, 9, "c"))
                .put(mark("intro", "skip", -1, 2, "d"))
                .put(mark("sponsor", "skip", 7, 6, "e"))
                .put(mark("intro", "mute", 1, 4, "f").put("cid", 43))
                .put(mark("intro", "skip", 1, 1, "g"))
                .put(mark("intro", "jump", 1, 10, "h"))
                .put(mark("intro", "skip", 1, 999999999, "i"));
        List<SponsorBlock.Segment> list = SponsorBlock.parse(input, 42);
        assertEquals(2, list.size());
        assertEquals(1234, list.get(0).start);
        assertEquals(8000, list.get(1).end);
        assertEquals("https://bsb.prts.cc", SponsorBlock.SERVER);
    }

    @Test public void overlapsJumpOnceAndUndoDoesNotJumpAgain() throws Exception {
        SponsorBlock b = build(SponsorBlock.ALWAYS, mark("intro","skip", 5,15,"a"),
                mark("sponsor","skip",13,17,"b"), mark("outro","skip",17,19,"c"));
        assertNull(b.at(4999, 30000, true));
        assertEquals(19000, b.skip(b.at(5050, 30000, true), 5050, 30000));
        assertNull(b.at(18000, 30000, true));
        assertEquals(5000, b.undo());
        assertEquals(-1, b.undo());
        assertNull(b.at(6000, 30000, true));
        assertNull(b.at(16100, 30000, true));
        b.onSeek();
        assertNotNull(b.at(5050, 30000, true));
    }

    @Test public void oncePersistsAcrossExplicitSeeksButNotParts() throws Exception {
        JSONObject row = mark("sponsor", "skip", 3, 8, "s");
        SponsorBlock b = build(SponsorBlock.ONCE, row);
        assertEquals(8000, b.skip(b.at(3000, 10000, true), 3000, 10000));
        b.onSeek();
        assertNull(b.at(3000, 10000, true));
        assertNotNull(build(SponsorBlock.ONCE, row).at(3000, 10000, true));
    }

    @Test public void offHighlightWholeVideoAndOutOfBoundsDoNotJump() throws Exception {
        SponsorBlock b = build(SponsorBlock.ALWAYS,
                mark("poi_highlight", "skip", 0, 10, "a"),
                mark("exclusive_access","skip",0,10,"b"),
                mark("intro","skip",1,80,"c"), mark("jumpscare","mute",1,80,"d"));
        assertNull(b.at(2000, 10000, true));
        assertFalse(b.muteAt(2000, 10000));
        assertEquals("poi", b.marks.get(0).action);
        for (int mode : new int[]{SponsorBlock.OFF, SponsorBlock.MARK}) {
            SponsorBlock ignored = build(mode, mark("intro","skip", 0, 10, "e"));
            assertNull(ignored.at(10, 12000, true));
            assertNull(ignored.at(10, 12000, false));
        }
    }

    @Test public void manualSkipAndMuteNeedConfirmation() throws Exception {
        SponsorBlock b = build(SponsorBlock.MANUAL, mark("interaction", "skip", 1, 5, "a"),
                mark("jumpscare", "mute", 6, 10, "b"));
        assertNull(b.at(1500, 12000, true));
        assertEquals(5000, b.skip(b.at(1500, 12000, false), 1500, 12000));
        assertFalse(b.muteAt(6100, 12000));
        b.toggleMute(b.at(6100, 12000, false));
        assertTrue(b.muteAt(6200, 12000));
        assertFalse(b.muteAt(10000, 12000));
        assertFalse(b.muteAt(6400, 12000));
    }

    @Test public void overlappingMuteKeepsSilenceAndRestoresOnce() throws Exception {
        SponsorBlock b = build(SponsorBlock.ONCE, mark("jumpscare","mute",1,5,"a"),
                mark("sponsor","mute",4,8,"b"));
        assertFalse(b.muteAt(999, 9000));
        assertTrue(b.muteAt(1100, 9000));
        assertTrue(b.muteAt(4200, 9000));
        assertTrue(b.muteAt(6800, 9000));
        assertFalse(b.muteAt(8000, 9000));
        b.onSeek();
        assertFalse(b.muteAt(1200, 9000));
    }

    @Test public void minimumAppliesToIntervalsAndPreservesMarkers() throws Exception {
        SponsorBlock data = build(SponsorBlock.ALWAYS,
                mark("sponsor", "skip", 1, 1.999, "short"),
                mark("poi_highlight", "poi", 2, 2, "point"),
                mark("interaction", "mute", 3, 3.2, "quiet"),
                mark("intro", "skip", 5, 6, "long"));
        int[] modes = new int[SponsorBlock.KEYS.length];
        SponsorBlock filtered = new SponsorBlock(data.marks, modes, 1000);
        assertEquals(2, filtered.visibleCount(10000));
        assertNull(filtered.at(1000, 10000, true));
        assertFalse(filtered.muteAt(3001, 10000));
        assertNotNull(filtered.at(5000, 10000, true));
        filtered.watchThrough(6000);
        assertNull(filtered.at(5100, 10000, true));
        filtered.onSeek();
        assertNotNull(filtered.at(5100, 10000, true));
    }

    @Test public void watchingOneSegmentTemporarilySuppressesLongerOverlappingMarks() throws Exception {
        SponsorBlock b = build(SponsorBlock.ONCE,
                mark("intro", "skip", 5, 15, "a"), mark("jumpscare", "mute", 6, 11, "b"));
        b.watchThrough(7600);
        assertNull(b.at(5500, 55000, true));
        assertFalse(b.muteAt(6900, 55000));
        assertTrue(b.muteAt(7700, 55000));
        assertNotNull(b.at(7700, 55000, true));
        b.onSeek();
        assertNotNull(b.at(5600, 55000, true));
    }

    @Test public void refreshingTheSamePartKeepsUndoAndOnceButHonorsAuthoritativeRemoval() throws Exception {
        SponsorBlock b = build(SponsorBlock.ONCE, mark("sponsor", "skip", 5, 8, "a"));
        assertEquals(8000, b.skip(b.at(5100, 16000, true), 5100, 16000));
        List<SponsorBlock.Segment> updated = build(SponsorBlock.ONCE,
                mark("sponsor", "skip", 5, 8, "a"), mark("intro", "mute", 9, 12, "b")).marks;
        b.replaceMarks(updated);
        assertEquals(5000, b.undo());
        b.onSeek();
        assertNull(b.at(5100, 16000, true));
        assertTrue(b.muteAt(9400, 16000));
        b.replaceMarks(java.util.Collections.emptyList());
        assertEquals(0, b.visibleCount(16000));
        assertFalse(b.muteAt(9500, 16000));
        b.replaceMarks(updated);
        assertNotNull(b.at(5100, 16000, true));
    }

    @Test public void liveRuleChangesPreserveOnceAndUndoButReleaseDisabledMutes() throws Exception {
        SponsorBlock player = build(SponsorBlock.ONCE, mark("sponsor", "skip", 5, 8, "a"),
                mark("intro", "mute", 10, 12, "b"));
        int[] rules = new int[SponsorBlock.KEYS.length];
        Arrays.fill(rules, SponsorBlock.ONCE);
        assertEquals(8000, player.skip(player.at(5100, 16000, true), 5100, 16000));
        rules[3] = SponsorBlock.MARK;
        player.configure(rules, 0);
        assertEquals(5000, player.undo());
        player.onSeek();
        assertNull(player.at(5100, 16000, true));
        assertTrue(player.muteAt(10100, 16000));
        player.configure(rules, 500);
        assertTrue(player.muteAt(10200, 16000));
        rules[5] = SponsorBlock.MANUAL;
        player.configure(rules, 500);
        assertFalse(player.muteAt(10300, 16000));
        player.toggleMute(player.at(10300, 16000, false));
        assertTrue(player.muteAt(10400, 16000));
        player.configure(rules, 2200);
        assertFalse(player.muteAt(10500, 16000));
        assertEquals(1, player.visibleCount(16000));
        player.configure(rules, 0);
        assertFalse(player.muteAt(10600, 16000));
        rules[5] = SponsorBlock.OFF;
        player.configure(rules, 0);
        assertNull(player.at(10700, 16000, false));
    }

    @Test public void resumingAfterUndoPreservesTheChosenPartOnly() throws Exception {
        SponsorBlock before = build(SponsorBlock.ALWAYS, mark("sponsor", "skip", 5, 17, "first"));
        assertEquals(17000, before.skip(before.at(5050, 55000, true), 5050, 55000));
        assertEquals(5000, before.undo());
        Video first = new Video("BV1234567890", 1, 42, "demo", "author", "", 0, 55, 1, "", 0);
        Video second = new Video(first.bvid, 1, 43, "demo", "author", "", 0, 55, 2, "", 0);
        Video checkpoint = first.progress(7800, before.watchUntil(7800));
        Video restored = Video.restore(checkpoint.json().toString());
        assertEquals(7800, first.resumeFrom(restored).position);
        assertEquals(17000, first.resumeFrom(restored).watchUntil);
        assertEquals(0, second.resumeFrom(restored).position);
        assertEquals(0, second.resumeFrom(restored).watchUntil);
        assertEquals(0, restored.progress(0).watchUntil);
        SponsorBlock after = build(SponsorBlock.ALWAYS, mark("sponsor", "skip", 5, 17, "first"));
        after.watchThrough(restored.watchUntil);
        assertNull(after.at(restored.position, 55000, true));
        assertEquals(0, after.watchUntil(17000));
        after.onSeek();
        assertNotNull(after.at(6500, 55000, true));
    }
}
