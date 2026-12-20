import com.example.piliplus.TvDmRules;
import com.example.piliplus.TvDmTracks;

class TvDanmakuCheck {
    static TvDmRules rules(int rows, boolean massive, boolean convert) {
        return new TvDmRules(1000, rows, 10000, 3000, false, massive, convert, false, false, false);
    }
    static void expect(boolean ok) {
        if (!ok) throw new AssertionError();
    }

    public static void main(String[] args) {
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
        lanes.clear();
        expect(lanes.getItems().isEmpty());
        System.out.println("TV native danmaku checks passed");
    }
}
