package com.seer2.origin;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.os.Binder;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Process;
import android.os.RemoteException;

/**
 * Relaunch from a separate process, only after the old AIR process has died.
 */
public final class RestartActivity extends Activity {
    private boolean armed;

    static void launchFrom(Activity source) {
        Bundle handoff = new Bundle();
        handoff.putInt("pid", Process.myPid());
        handoff.putBinder("source", new Binder());
        source.startActivity(new Intent(source, RestartActivity.class).putExtras(handoff));
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (armed) return;
        armed = true;
        Bundle handoff = getIntent().getExtras();
        int oldPid = handoff.getInt("pid");
        IBinder source = handoff.getBinder("source");
        if (oldPid <= 0 || oldPid == Process.myPid() || source == null) {
            throw new IllegalStateException("Invalid restart handoff");
        }
        try {
            source.linkToDeath(() -> runOnUiThread(this::relaunch), 0);
            Process.killProcess(oldPid);
        } catch (RemoteException alreadyExited) {
            relaunch();
        }
    }

    private void relaunch() {
        String pkg = getPackageName();
        startActivity(Intent.makeRestartActivityTask(new ComponentName(pkg, pkg + ".AIRAppEntry")));
        finish();
        Process.killProcess(Process.myPid());
    }
}
