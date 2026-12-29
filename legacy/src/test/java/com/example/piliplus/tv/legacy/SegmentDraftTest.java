package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;

import okhttp3.Request;

public final class SegmentDraftTest {
    static final String USER = "0123456789abcdeF0123456789abcdeF";
    final Video part = new Video("BV1234567890", 12, 33744777800L, "title", "author", "", 0,
            100, 2, "second", 0);

    @Test public void localDraftSurvivesRestartBeforeRecordingItsEnd() {
        SegmentDraft draft = new SegmentDraft(8371);
        SegmentDraft other = new SegmentDraft(13456);
        other.classify(11);
        other.set(false, 15910, 30000);
        String encoded = SegmentDraft.encode(Arrays.asList(draft, other));
        List<SegmentDraft> rows = SegmentDraft.decode(encoded);
        assertEquals(2, rows.size());
        assertEquals(8371, rows.get(0).start);
        assertNotNull(rows.get(0).issue(30000));
        assertEquals(SegmentDraft.MUTE, rows.get(1).action);
        assertNull(rows.get(1).issue(30000));
        assertEquals(encoded, SegmentDraft.encode(rows));
        assertTrue(SegmentDraft.decode("broken").isEmpty());
        assertTrue(SegmentDraft.decode("[[100,300,\"jumpscare\",\"skip\"]]").isEmpty());
        assertEquals(SegmentDraft.MAX, SegmentDraft.decode(
                SegmentDraft.encode(Collections.nCopies(20, draft))).size());
    }

    @Test public void submissionUsesCorrectPartAndMillisecondPrecision() throws Exception {
        SegmentDraft draft = new SegmentDraft(1234);
        assertThrows(IllegalArgumentException.class, () -> draft.submission(part, 101234, USER, "test"));
        draft.set(false, 3123, 120000);
        JSONObject data = draft.submission(part, 101234, USER, "test");
        assertEquals("33744777800", data.get("cid"));
        assertEquals(part.bvid, data.get("videoID"));
        assertEquals("PiliPlus/test", data.get("userAgent"));
        assertEquals(101.234, data.getDouble("videoDuration"), 0.00001);
        assertEquals(1, data.getJSONArray("segments").length());
        JSONObject row = data.getJSONArray("segments").getJSONObject(0);
        assertEquals("sponsor", row.getString("category"));
        assertEquals("skip", row.getString("actionType"));
        JSONArray span = row.getJSONArray("segment");
        assertEquals(1.234, span.getDouble(0), 0.00001);
        assertEquals(3.123, span.getDouble(1), 0.00001);
        Request request = new Community(CommunityEndpoint.DEFAULT).submit(data);
        assertEquals("https://bsb.prts.cc/api/skipSegments", request.url().toString());
        assertEquals("POST", request.method());
        assertNull(request.header("Cookie"));
        assertNull(request.header("Authorization"));
    }

    @Test public void categoryConstrainsActionAndRange() throws Exception {
        SegmentDraft draft = new SegmentDraft(9876);
        draft.end = 45000;
        draft.classify(4);
        assertEquals(SegmentDraft.POINT, draft.action);
        assertEquals("[9.876,9.876]", draft.submission(part, 10000, USER, "test")
                .getJSONArray("segments").getJSONObject(0).getJSONArray("segment").toString());
        draft.classify(2);
        assertEquals(SegmentDraft.FULL, draft.action);
        assertEquals("[0,0]", draft.submission(part, 10000, USER, "test")
                .getJSONArray("segments").getJSONObject(0).getJSONArray("segment").toString());
        for (int i = 0; i < SponsorBlock.KEYS.length; i++) {
            draft.classify(i);
            assertTrue(draft.allows(draft.action));
        }
        draft.classify(8);
        assertEquals(SegmentDraft.SKIP, draft.action);
        assertNotNull(draft.issue(11000));
        draft.set(false, Long.MAX_VALUE, 11000);
        assertEquals(11000, draft.end);
        assertNull(draft.issue(11000));
    }

    @Test public void votesRequireAnActualIdAndExplicitDirection() throws Exception {
        assertFalse(Community.canVote("1/skip/5000/20000"));
        assertFalse(Community.validUser("too short"));
        assertThrows(IllegalArgumentException.class, () -> new Community(CommunityEndpoint.DEFAULT).vote("1/skip/1/2", 0, USER));
        assertThrows(IllegalArgumentException.class, () -> new Community(CommunityEndpoint.DEFAULT).vote("ab9", -1, USER));
        Request request = new Community(CommunityEndpoint.DEFAULT).vote("test-79", 0, USER);
        assertEquals("/api/voteOnSponsorTime", request.url().encodedPath());
        assertEquals("0", request.url().queryParameter("type"));
        assertEquals("test-79", request.url().queryParameter("UUID"));
        assertEquals(USER, request.url().queryParameter("userID"));
        assertNull(request.header("Cookie"));
    }

    @Test public void onlySingleValidAcknowledgementCanClearADraft() {
        assertTrue(Community.acknowledged("[\"id-test\"]"));
        assertTrue(Community.acknowledged("[{\"UUID\":\"abcd_1234\"}]"));
        for (String raw : new String[]{"", "ok", "42", "{}", "[]", "[null]", "[{}]", "[\"\"]",
                "[{\"UUID\":null}]", "[\"first\",\"second\"]"})
            assertFalse(Community.acknowledged(raw));
    }
}
