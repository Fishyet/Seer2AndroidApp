package com.seer2.origin;

import android.graphics.Point;
import com.adobe.fre.FREContext;
import com.adobe.fre.FREExtension;
import com.adobe.fre.FREFunction;
import com.adobe.fre.FREObject;

import java.util.HashMap;
import java.util.Map;

public final class Seer2Extension implements FREExtension {
    @Override
    public void initialize() {
    }

    @Override
    public void dispose() {
    }

    @Override
    public FREContext createContext(String type) {
        return new FREContext() {
            @Override
            public void dispose() {
            }

            @Override
            public Map<String, FREFunction> getFunctions() {
                Map<String, FREFunction> functions = new HashMap<>();
                functions.put("current", (context, args) -> {
                    try {
                        return FREObject.newObject(app(context).activeScale);
                    } catch (Exception error) {
                        throw new IllegalStateException("Cannot read render scale", error);
                    }
                });
                functions.put("select", (context, args) -> {
                    try {
                        app(context).saveScale(args[0].getAsInt());
                    } catch (Exception error) {
                        throw new IllegalStateException("Cannot save render scale", error);
                    }
                    return null;
                });
                functions.put("viewport", (context, args) -> {
                    try {
                        Point size = app(context).viewport();
                        return FREObject.newObject("flash.geom.Point", new FREObject[]{
                            FREObject.newObject(size.x), FREObject.newObject(size.y)
                        });
                    } catch (Exception error) {
                        throw new IllegalStateException("Cannot read AIR viewport", error);
                    }
                });
                functions.put("startProxy", (context, args) -> {
                    try {
                        String remote = args.length > 0 && args[0] != null ? args[0].getAsString() : "";
                        return FREObject.newObject(app(context).startProxy(remote));
                    } catch (Exception error) {
                        throw new IllegalStateException("Cannot start cache proxy", error);
                    }
                });
                functions.put("cacheStats", (context, args) -> {
                    try {
                        return FREObject.newObject(app(context).cacheStats());
                    } catch (Exception error) {
                        throw new IllegalStateException("Cannot read cache stats", error);
                    }
                });
                functions.put("clearCache", (context, args) -> {
                    try {
                        return FREObject.newObject(app(context).clearCache());
                    } catch (Exception error) {
                        throw new IllegalStateException("Cannot clear cache", error);
                    }
                });
                functions.put("closeApp", (context, args) -> {
                    app(context).closeApp(context.getActivity());
                    return null;
                });
                functions.put("restartApp", (context, args) -> {
                    app(context).restartApp(context.getActivity());
                    return null;
                });
                functions.put("clearAppData", (context, args) -> {
                    try {
                        return FREObject.newObject(app(context).clearAppData());
                    } catch (Exception error) {
                        throw new IllegalStateException("Cannot clear app data", error);
                    }
                });
                return functions;
            }
        };
    }

    private static Seer2Application app(FREContext context) {
        return (Seer2Application) context.getActivity().getApplication();
    }
}
