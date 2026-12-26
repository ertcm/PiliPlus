package com.example.piliplus.tv.legacy;

/** A bounded set of choices, shared by the TV settings and playback menus. */
final class CommentStyle {
    enum Option {
        FONT("字号", 1, "小", "标准", "大", "特大"),
        OPACITY("不透明度", 0, "100%", "80%", "60%", "40%"),
        RANGE("显示范围", 3, "上方 1/4", "上方 1/2", "上方 3/4", "全屏"),
        GAP("行距", 1, "紧凑", "标准", "宽松"),
        SPEED("滚动速度", 1, "慢", "标准", "快", "更快"),
        ROWS("最大行数", 0, "自动", "2 行", "4 行", "6 行", "8 行"),
        TYPE("显示类型", 0, "全部", "只看滚动", "只看固定", "隐藏底部");

        final String title, key;
        final String[] labels;
        final int initial;

        Option(String title, int initial, String... labels) {
            this.title = title;
            this.initial = initial;
            this.labels = labels;
            this.key = "comment." + name();
        }

        int valid(int index) { return index < 0 || index >= labels.length ? initial : index; }
    }

    interface Selection { int value(Option option); }

    private static final int[] SIZES = {23, 29, 35, 42};
    private static final int[] TRAVEL = {11500, 8500, 6500, 5000};
    private static final int[] GAPS = {110, 125, 150};
    final int size, opacity, range, linePercent, travel, maxRows, type;

    CommentStyle(boolean light, Selection settings) {
        size = SIZES[Option.FONT.valid(settings.value(Option.FONT))];
        opacity = 255 - 51 * Option.OPACITY.valid(settings.value(Option.OPACITY));
        range = 25 * (1 + Option.RANGE.valid(settings.value(Option.RANGE)));
        linePercent = GAPS[Option.GAP.valid(settings.value(Option.GAP))];
        travel = TRAVEL[Option.SPEED.valid(settings.value(Option.SPEED))];
        int requested = 2 * Option.ROWS.valid(settings.value(Option.ROWS));
        maxRows = requested == 0 ? (light ? 4 : 8) : requested;
        type = Option.TYPE.valid(settings.value(Option.TYPE));
    }

    boolean visible(int mode) {
        if (mode < 1 || mode > 5) return false;
        if (type == 1) return mode <= 3;
        if (type == 2) return mode >= 4;
        return type != 3 || mode != 4;
    }

    // A physical lane is either free or occupied, so rows anchored to the
    // bottom cannot overlap rows coming from the top in a small display area.
    int slots(int height, float step) {
        return Math.max(1, Math.min(64, (int) (height * (range / 100f) / Math.max(1f, step))));
    }

    float offset(int height, float step, int count) {
        return Math.max(0f, (height * (range / 100f) - count * step) * .5f);
    }
}
