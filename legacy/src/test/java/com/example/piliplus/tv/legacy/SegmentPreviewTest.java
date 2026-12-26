package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

public final class SegmentPreviewTest {
    private SegmentDraft range() {
        SegmentDraft draft = new SegmentDraft(2794);
        draft.set(false, 7553, 55000);
        return draft;
    }

    @Test public void previewSeeksOnlyOnceAndKeepsTheOriginalPlayhead() {
        SegmentPreview preview = new SegmentPreview(range(), true, 21103, 55000);
        assertEquals(794, preview.from);
        assertEquals(SegmentPreview.CONTINUE, preview.step(2500));
        assertEquals(7553, preview.step(2820));
        assertEquals(SegmentPreview.CONTINUE, preview.step(7380));
        assertEquals(SegmentPreview.CONTINUE, preview.step(8200));
        assertEquals(SegmentPreview.RETURN, preview.step(9953));
        assertEquals(21103, preview.origin);
    }

    @Test public void originalNeverSkipsOrMutes() {
        SegmentDraft draft = range();
        SegmentPreview original = new SegmentPreview(draft, false, 21103, 55000);
        assertEquals(SegmentPreview.CONTINUE, original.step(2900));
        assertEquals(SegmentPreview.CONTINUE, original.step(5800));
        draft.action = SegmentDraft.MUTE;
        assertFalse(new SegmentPreview(draft, false, 21103, 55000).silent(5800));
    }

    @Test public void onlyTheDraftMuteWindowIsSilent() {
        SegmentDraft draft = range();
        draft.action = SegmentDraft.MUTE;
        SegmentPreview preview = new SegmentPreview(draft, true, 100, 55000);
        assertFalse(preview.silent(2793));
        assertTrue(preview.silent(2794));
        assertTrue(preview.silent(7552));
        assertFalse(preview.silent(7553));
        assertEquals(SegmentPreview.CONTINUE, preview.step(4900));
    }

    @Test public void beginningPointAndEndingCutsDoNotCrossTheFileBoundary() {
        SegmentDraft draft = new SegmentDraft(900);
        draft.end = 5000;
        SegmentPreview tail = new SegmentPreview(draft, true, 3100, 5000);
        assertEquals(0, tail.from);
        assertEquals(SegmentPreview.RETURN, tail.step(950));
        draft.classify(4);
        assertEquals(3300, new SegmentPreview(draft, false, 0, 5000).stop);
        draft.classify(2);
        assertEquals(2400, new SegmentPreview(draft, false, 0, 5000).stop);
        draft = new SegmentDraft(Integer.MAX_VALUE - 4000);
        draft.end = Integer.MAX_VALUE - 100;
        assertTrue(new SegmentPreview(draft, false, 0, Integer.MAX_VALUE).stop > 0);
    }
}
