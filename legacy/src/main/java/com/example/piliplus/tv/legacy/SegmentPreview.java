package com.example.piliplus.tv.legacy;

/** A temporary edit session. Never applies, votes on or consumes community marks. */
final class SegmentPreview {
    static final int CONTINUE = -1, RETURN = -2;
    final int origin, from, start, end, stop;
    final String label;
    private final int action;
    private boolean skipped;

    SegmentPreview(SegmentDraft draft, boolean effect, int origin, int duration) {
        this.origin = origin;
        this.action = effect ? draft.action : -1;
        start = draft.action == SegmentDraft.FULL ? 0 : draft.start;
        end = draft.interval() ? Math.min(duration, draft.end) : start;
        from = Math.max(0, start - 2000);
        // Allow time on both sides of a cut. Keep away from the decoder's EOS.
        int boundary = duration > 350 ? duration - 200 : duration;
        stop = (int) Math.min(boundary, (long) end + 2400);
        label = (effect ? "预览" + SegmentDraft.LABELS[draft.action] : "观看原片段") + "    确定或返回结束";
    }

    int step(int time) {
        if (time >= stop) return RETURN;
        if (action == SegmentDraft.SKIP && !skipped && time >= start) {
            skipped = true;
            if (end >= stop) return RETURN;
            if (time < end) return end;
        }
        return CONTINUE;
    }

    boolean silent(int time) {
        return action == SegmentDraft.MUTE && time >= start && time < end;
    }
}
