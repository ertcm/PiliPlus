import com.example.piliplus.TvDmRules;
import com.example.piliplus.TvDmTracks;

class TvDanmakuCheck {
    static TvDmRules rules(int rows, boolean massive, boolean convert) {
        return new TvDmRules(1000, rows, 10000, 3000, false, massive, convert, false, false, false);
    }
    static void expect(boolean ok) {
        if (!ok) throw new AssertionError();
    }

    // Keep this reproducible. A full set of lanes or a self-send may
    // reject an incoming item, but must not erase an existing visible one.
    static void checkMixedBursts() {
        var random = new java.util.Random(271828);
        int checks = 0;
        for (int flags = 0; flags < 8; flags++) {
            for (int rows : new int[]{1, 3, 9}) {
                var options = new TvDmRules(1280, rows, 6000, 1600,
                        (flags & 1) != 0, (flags & 2) != 0, (flags & 4) != 0,
                        false, false, false);
                var tracks = new TvDmTracks<Integer>(options);
                long now = 1_000_000_000L;
                for (int frame = 0; frame < 2000; frame++) {
                    now += (12 + random.nextInt(28)) * 1_000_000L;
                    tracks.advance(now);
                    var before = new java.util.ArrayList<>(tracks.getItems());
                    for (int j = 0; j < 2; j++) {
                        int type = random.nextInt(4);
                        int id = frame * 2 + j;
                        tracks.add(type == 3 ? 0 : type, 40 + random.nextInt(600),
                                random.nextInt(75) == 0, 10000 + random.nextInt(450000), () -> id);
                    }
                    var after = new java.util.HashSet<>(tracks.getItems());
                    for (var item : before) {
                        if (item.getType() != 0 || item.getX() >= options.getWidth()) continue;
                        if (!after.contains(item)) {
                            throw new AssertionError("lost visible item, flags=" + flags
                                    + ", rows=" + rows + ", frame=" + frame);
                        }
                        checks++;
                    }
                    expect(tracks.getMoving() == tracks.getScrollAdded()
                            - tracks.getScrollExited() - tracks.getScrollRemoved());
                }
            }
        }
        System.out.println("Verified " + checks + " visible rolling items in mixed bursts");
    }

    public static void main(String[] args) {
        checkMixedBursts();
        var lanes = new TvDmTracks<String>(rules(1, false, false));
        expect(lanes.add(0, 100, false, 100, () -> "first"));
        lanes.advance(1_000_000_000L);
        lanes.advance(2_000_000_000L);
        var first = lanes.getItems().get(0);
        expect(first.getX() == 890f);
        // Room at entry but a long message would catch the first before exit.
        expect(!lanes.add(0, 500, false, 100, () -> { throw new AssertionError(); }));
        expect(lanes.add(0, 100, false, 100, () -> "second"));
        lanes.freeze();
        lanes.advance(52_000_000_000L);
        expect(first.getX() == 890f);
        lanes.advance(63_000_000_000L);
        expect(lanes.getItems().isEmpty());

        // A top/bottom comment arriving halfway through the scroll must
        // never erase an already visible glyph, even on a one-row display.
        for (int type : new int[]{1, 2}) {
            lanes.clear();
            lanes.update(rules(1, false, false));
            expect(lanes.add(0, 100, false, 100, () -> "moving"));
            lanes.advance(1_000_000_000L);
            lanes.advance(6_000_000_000L);
            var mid = lanes.getItems().get(0);
            expect(mid.getX() == 450f);
            expect(!lanes.add(type, 100, false, 100, () -> "blocked"));
            expect(lanes.getItems().get(0) == mid && lanes.getMoving() == 1);
            lanes.advance(7_000_000_000L);
            expect(mid.getX() == 340f);
            expect(lanes.add(type, 100, false, 100, () -> "safe"));
            expect(lanes.getItems().get(0) == mid);
            lanes.advance(10_900_000_000L);
            expect(lanes.getMoving() == 1);
            lanes.advance(11_100_000_000L);
            expect(lanes.getItems().isEmpty());
        }

        // Resizing with only the tail still visible must not lose it.
        lanes.clear();
        expect(lanes.add(0, 100, false, 10, () -> "tail"));
        lanes.advance(1_000_000_000L);
        lanes.advance(10_650_000_000L);
        var tail = lanes.getItems().get(0);
        expect(tail.getX() < -50f && tail.getX() > -100f);
        lanes.update(new TvDmRules(2000, 1, 10000, 3000, false, false, false, false, false, false));
        lanes.advance(10_660_000_000L);
        expect(lanes.getMoving() == 1 && tail.getX() + tail.getWidth() > 0);
        lanes.advance(11_010_000_000L);
        expect(lanes.getMoving() == 0);
        // Reuse a busy lane only if the fixed item will be gone before
        // the scroll reaches the center. A long scroll moves faster.
        lanes.clear();
        lanes.update(rules(1, false, false));
        expect(lanes.add(0, 100, false, 10, () -> "short"));
        expect(lanes.add(1, 100, false, 10, () -> "expires before crossing"));
        lanes.advance(1_000_000_000L);
        lanes.advance(4_000_000_000L);
        expect(lanes.getMoving() == 1 && lanes.getItems().size() == 1);
        expect(!lanes.add(2, 100, false, 10, () -> "would overlap"));
        lanes.clear();
        expect(lanes.add(0, 1000, false, 10, () -> "long"));
        expect(!lanes.add(1, 100, false, 10, () -> "would overlap long"));
        lanes.clear();
        lanes.update(new TvDmRules(1000, 1, 10000, 3000, true, false, false, false, false, false));
        expect(lanes.add(0, 1800, false, 10, () -> "wide fixed-speed scroll"));
        expect(lanes.add(2, 100, false, 10, () -> "safe before crossing"));
        lanes.advance(1_000_000_000L);
        lanes.advance(11_000_000_000L);
        expect(lanes.getMoving() == 1 && lanes.getItems().get(0).getX() == 0);
        lanes.advance(28_990_000_000L);
        expect(lanes.getMoving() == 1);
        lanes.advance(29_100_000_000L);
        expect(lanes.getMoving() == 0);
        // Conflict conversion must create a new rolling item, leaving the
        // previous one alone. This applies even when a fixed self-send arrives.
        lanes.update(rules(1, false, true));
        expect(lanes.add(0, 100, false, 10, () -> "existing"));
        lanes.advance(30_000_000_000L);
        lanes.advance(35_000_000_000L);
        var original = lanes.getItems().get(0);
        expect(lanes.add(2, 100, true, 10, () -> "converted"));
        expect(lanes.getMoving() == 2 && lanes.getItems().get(0) == original);
        expect(lanes.getItems().get(1).getType() == 0);
        lanes.clear();
        expect(lanes.getScrollAdded() == lanes.getScrollExited() + lanes.getScrollRemoved());
        expect(lanes.getBlockedFixed() > 0);

        lanes.update(rules(3, false, false));
        expect(lanes.add(1, 100, false, 10, () -> "top"));
        expect(lanes.add(2, 100, false, 10, () -> "bottom"));
        expect(lanes.add(0, 100, false, 10, () -> "middle"));
        expect(lanes.getItems().get(0).getRow() == 0);
        expect(lanes.getItems().get(1).getRow() == 2 && lanes.getItems().get(1).getX() == 450f);
        expect(lanes.getItems().get(2).getRow() == 1);
        expect(lanes.getMoving() == 1);
        expect(!lanes.add(1, 100, false, 10, () -> "cannot crowd out all moving lines"));
        lanes.update(rules(1, false, false));
        expect(lanes.getMoving() == 0);
        expect(lanes.getItems().size() == 1);
        expect(!lanes.add(1, 100, true, 10, () -> "no implicit conversion"));
        lanes.clear();
        lanes.update(rules(1, false, true));
        expect(lanes.add(2, 1300, true, 10, () -> "converted"));
        expect(lanes.getItems().get(0).getType() == 0);
        lanes.update(new TvDmRules(1000, 1, 5000, 1000, true, false, false, true, false, false));
        expect(lanes.getItems().isEmpty());
        expect(!lanes.add(0, 100, true, 10, () -> "filtered"));
        lanes.update(rules(2, true, true));
        for (int i = 0; i < 500; i++) lanes.add(0, 100, false, 1024 * 1024, () -> "burst");
        expect(lanes.getItems().size() == 20);
        expect(lanes.add(0, 100, true, 1024 * 1024, () -> "own"));
        expect(lanes.getItems().size() == 20);
        lanes.advance(1_000_000_000L);
        lanes.advance(6_000_000_000L);
        var live = new java.util.ArrayList<>(lanes.getItems());
        expect(!lanes.add(0, 100, true, 1024 * 1024, () -> "would evict visible"));
        expect(lanes.getItems().equals(live));
        lanes.clear();
        expect(lanes.getItems().isEmpty());
        expect(lanes.getScrollAdded() == lanes.getScrollExited() + lanes.getScrollRemoved());
        System.out.println("TV native danmaku checks passed");
    }
}
