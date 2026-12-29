package com.example.piliplus.tv.legacy;

import android.view.KeyEvent;
import android.view.View;
import android.view.ViewConfiguration;

/** Defer the tap until release so a held MENU never also runs the tap action. */
final class MenuKeyPress {
    interface Timer { void post(Runnable task, long delay); }

    private final int timeout;
    private final Timer timer;
    private final Runnable tap, hold;
    private Runnable pending;

    MenuKeyPress(View view, Runnable tap, Runnable hold) {
        this(ViewConfiguration.getLongPressTimeout(), view::postDelayed, tap, hold);
    }

    MenuKeyPress(int timeout, Timer timer, Runnable tap, Runnable hold) {
        this.timeout = timeout;
        this.timer = timer;
        this.tap = tap;
        this.hold = hold;
    }

    boolean handle(KeyEvent event) {
        boolean down = event.getAction() == KeyEvent.ACTION_DOWN;
        if (event.getKeyCode() != KeyEvent.KEYCODE_MENU) {
            if (down) cancel();
            return false;
        }
        if (event.isCanceled()) cancel();
        else if (down || event.getAction() == KeyEvent.ACTION_UP)
            key(down, event.getRepeatCount() != 0, event.isLongPress(),
                    event.getEventTime() - event.getDownTime());
        return true;
    }

    void key(boolean down, boolean repeat, boolean longPress, long elapsed) {
        if (down && !repeat) {
            // Some TV remotes send only DOWN and UP. A previous tap's timer can
            // still fire during a second press, so match the exact pending task.
            pending = new Runnable() {
                @Override public void run() {
                    if (pending != this) return;
                    cancel();
                    hold.run();
                }
            };
            timer.post(pending, Math.max(0, timeout - elapsed));
        }
        if (pending == null) return;
        if (longPress || elapsed >= timeout) pending.run();
        else if (!down) {
            cancel();
            if (tap != null) tap.run();
        }
    }

    void cancel() { pending = null; }
}
