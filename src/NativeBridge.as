package {
import flash.external.ExtensionContext;
import flash.geom.Point;

public class NativeBridge {
    private static const context:ExtensionContext =
        ExtensionContext.createExtensionContext("com.seer2.origin.native", null);

    public static function current():int {
        return int(context.call("current"));
    }

    public static function select(percent:int):void {
        context.call("select", percent);
    }

    public static function viewport():Point {
        return Point(context.call("viewport"));
    }

    public static function startProxy(remoteBase:String):String {
        return String(context.call("startProxy", remoteBase));
    }

    public static function cacheStats():Object {
        try {
            return JSON.parse(String(context.call("cacheStats")));
        } catch (error:Error) {
            return { files: 0, bytes: 0, hits: 0, fetches: 0 };
        }
    }

    public static function clearCache():int {
        return int(context.call("clearCache"));
    }

    public static function closeApp():void {
        context.call("closeApp");
    }

    public static function restartApp():void {
        context.call("restartApp");
    }

    public static function clearAppData():Boolean {
        return Boolean(context.call("clearAppData"));
    }
}
}
