package com.seer2.origin;

import android.app.Activity;
import android.app.ActivityManager;
import android.app.Application;
import android.content.SharedPreferences;
import android.graphics.Point;
import android.os.Bundle;
import android.os.Process;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import com.adobe.air.AndroidActivityWrapper;

import java.io.File;
import java.io.IOException;

public final class Seer2Application extends Application implements Application.ActivityLifecycleCallbacks {
    private SharedPreferences preferences;
    private ResourceCacheProxy proxy;
    int activeScale;

    @Override
    public void onCreate() {
        super.onCreate();
        preferences = getSharedPreferences("display_settings", MODE_PRIVATE);
        proxy = new ResourceCacheProxy(new File(getCacheDir(), "game-cache-v2"));
        activeScale = preferences.getInt("percent", 100);
        if (activeScale == 90 || activeScale == 80) activeScale = 85;
        if (activeScale == 60) activeScale = 70;
        registerActivityLifecycleCallbacks(this);
    }

    String startProxy(String remoteBase) throws IOException {
        return proxy.start(remoteBase);
    }

    String cacheStats() {
        return proxy.statsJson();
    }

    int clearCache() throws IOException {
        return proxy.clearCache();
    }

    void closeApp(Activity activity) {
        proxy.stop();
        activity.runOnUiThread(() -> {
            activity.finishAndRemoveTask();
            Process.killProcess(Process.myPid());
        });
    }

    void restartApp(Activity activity) {
        proxy.stop();
        activity.runOnUiThread(() -> RestartActivity.launchFrom(activity));
    }

    boolean clearAppData() {
        proxy.stop();
        ActivityManager am = (ActivityManager) getSystemService(ACTIVITY_SERVICE);
        return am != null && am.clearApplicationUserData();
    }

    void saveScale(int percent) {
        if (percent != 0 && percent != 50 && percent != 70 && percent != 85 && percent != 100) {
            throw new IllegalArgumentException("Invalid render scale: " + percent);
        }
        if (!preferences.edit().putInt("percent", percent).commit()) {
            throw new IllegalStateException("Cannot write display preference");
        }
    }

    Point viewport() {
        View window = (View) AndroidActivityWrapper.GetAndroidActivityWrapper().getView().getParent();
        if (window.getParent() instanceof RenderHost) window = (View) window.getParent();
        return new Point(window.getWidth(), window.getHeight());
    }

    @Override
    public void onActivityStarted(Activity activity) {
        if (activeScale >= 100 || !isGameActivity(activity)) return;
        View airRoot = (View) AndroidActivityWrapper.GetAndroidActivityWrapper().getView().getParent();
        if (airRoot.getParent() instanceof RenderHost) return;
        ViewGroup content = (ViewGroup) airRoot.getParent();
        int index = content.indexOfChild(airRoot);
        ViewGroup.LayoutParams slot = airRoot.getLayoutParams();
        content.removeViewAt(index);
        content.addView(new RenderHost(airRoot, activeScale), index, slot);
        Log.i("Seer2Android", "RenderHost attached before first layout: " + !airRoot.isLaidOut());
    }

    private static final class RenderHost extends FrameLayout {
        private final View airRoot;
        private final int percent;

        RenderHost(View airRoot, int percent) {
            super(airRoot.getContext());
            this.airRoot = airRoot;
            this.percent = percent;
            addView(airRoot, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT,
                Gravity.TOP | Gravity.LEFT));
            airRoot.setPivotX(0);
            airRoot.setPivotY(0);
        }

        @Override
        protected void onMeasure(int widthSpec, int heightSpec) {
            int width = MeasureSpec.getSize(widthSpec);
            int height = MeasureSpec.getSize(heightSpec);
            float ratio = percent == 0 ? Math.min(1f, Math.max(1200f / width, 660f / height)) : percent / 100f;
            LayoutParams params = (LayoutParams) airRoot.getLayoutParams();
            params.width = Math.max(1, Math.round(width * ratio));
            params.height = Math.max(1, Math.round(height * ratio));
            airRoot.setScaleX((float) width / params.width);
            airRoot.setScaleY((float) height / params.height);
            super.onMeasure(widthSpec, heightSpec);
        }
    }

    @Override
    public void onActivityCreated(Activity activity, Bundle state) {
    }

    @Override
    public void onActivityResumed(Activity activity) {
    }

    @Override
    public void onActivityPaused(Activity activity) {
    }

    @Override
    public void onActivityStopped(Activity activity) {
    }

    @Override
    public void onActivitySaveInstanceState(Activity activity, Bundle state) {
    }

    @Override
    public void onActivityDestroyed(Activity activity) {
        if (isGameActivity(activity) && !activity.isChangingConfigurations()) proxy.stop();
    }

    private boolean isGameActivity(Activity activity) {
        return activity.getClass().getName().equals(getPackageName() + ".AIRAppEntry");
    }
}
