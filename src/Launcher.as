package {
import flash.desktop.NativeApplication;
import flash.display.DisplayObject;
import flash.display.Loader;
import flash.display.LoaderInfo;
import flash.display.Sprite;
import flash.display.StageScaleMode;
import flash.events.ErrorEvent;
import flash.events.Event;
import flash.events.IOErrorEvent;
import flash.events.InvokeEvent;
import flash.events.SecurityErrorEvent;
import flash.events.UncaughtErrorEvent;
import flash.filesystem.File;
import flash.filesystem.FileMode;
import flash.filesystem.FileStream;
import flash.net.URLLoader;
import flash.net.URLLoaderDataFormat;
import flash.net.URLRequest;
import flash.net.URLRequestHeader;
import flash.system.ApplicationDomain;
import flash.system.LoaderContext;
import flash.text.TextField;
import flash.text.TextFormat;
import flash.utils.ByteArray;

[SWF(width="1200", height="660", frameRate="30", backgroundColor="#152033")]
public class Launcher extends Sprite {
    private static const DLL_PATH:String = "dll/Seer2CoreDLL.swf";
    private static const DNS_RESOLVER:String = "https://dns.alidns.com/resolve";
    private var proxyBase:String;
    private var coreSwf:ByteArray;
    private var loginLoader:Loader;
    private var loginContent:DisplayObject;
    private var loginInfo:Object;
    private var message:TextField = new TextField();
    private var settings:SettingsOverlay;
    private var activeScale:int;

    public function Launcher() {
        stage.scaleMode = StageScaleMode.SHOW_ALL;
        activeScale = NativeBridge.current();
        graphics.beginFill(0x152033);
        graphics.drawRect(0, 0, 1200, 660);
        graphics.endFill();
        message.defaultTextFormat = new TextFormat("_sans", 18, 0xffffff);
        message.width = 1160;
        message.height = 160;
        message.x = message.y = 20;
        message.wordWrap = true;
        message.text = "正在检查游戏版本…";
        addChild(message);
        loaderInfo.uncaughtErrorEvents.addEventListener(UncaughtErrorEvent.UNCAUGHT_ERROR, onError);
        NativeApplication.nativeApplication.addEventListener(InvokeEvent.INVOKE, onInvoke);
    }

    override public function get width():Number {
        return 1200;
    }

    override public function get height():Number {
        return 660;
    }

    private function onInvoke(event:InvokeEvent):void {
        NativeApplication.nativeApplication.removeEventListener(InvokeEvent.INVOKE, onInvoke);
        cleanupLegacyCoreCache();
        var domain:String = JSON.parse(readText("launcher.json")).loginResourceDomain;
        if (!domain) throw new Error("未配置资源服务器查询域名");
        resolveResourceBase(domain);
    }

    private function resolveResourceBase(domain:String):void {
        message.text = "正在解析游戏资源地址…";
        var request:URLRequest = new URLRequest(DNS_RESOLVER + "?name=" + encodeURIComponent(domain) + "&type=TXT");
        request.requestHeaders = [new URLRequestHeader("Accept", "application/dns-json")];
        request.useCache = request.cacheResponse = false;
        request.idleTimeout = 5000;
        var loader:URLLoader = new URLLoader();
        var failed:Function = function (event:ErrorEvent):void {
            throw new Error("游戏资源 DNS 查询失败（" + domain + "）：" + event.text);
        };
        loader.addEventListener(IOErrorEvent.IO_ERROR, failed);
        loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, failed);
        loader.addEventListener(Event.COMPLETE, function (event:Event):void {
            var result:Object = JSON.parse(String(loader.data));
            if (result.Status == 0 && result.Answer is Array) {
                for each (var record:Object in result.Answer) {
                    if (record.type != 16) continue;
                    var url:String = String(record.data).replace(/^"|"$/g, "");
                    if (!/^https?:\/\/[^\s\/?#@]+(?:\/[^\s?#]*)?$/.test(url)) {
                        throw new Error("资源服务器 TXT 未提供有效的 HTTP 地址（" + domain + "）");
                    }
                    startResourceProxy(url);
                    return;
                }
            }
            throw new Error("未取得资源服务器 TXT 记录（" + domain + "，DNS 状态 " + result.Status + "）");
        });
        loader.load(request);
    }

    private function startResourceProxy(resourceBase:String):void {
        message.text = "正在检查游戏版本…";
        proxyBase = NativeBridge.startProxy(resourceBase);
        trace("[launcher] cache proxy base=" + proxyBase);
        settings = new SettingsOverlay(activeScale, proxyBase);
        stage.addChild(settings);

        var syncUrl:String = proxyBase.replace(/\/seer2\/$/, "/_proxy/sync-bloom");
        var sync:URLLoader = new URLLoader();
        sync.addEventListener(Event.COMPLETE, onBloomSynced);
        requestAbsolute(sync, syncUrl);
    }

    private function onBloomSynced(event:Event):void {
        var result:Object = JSON.parse(String(event.target.data));
        if (!result || !result.ok) {
            throw new Error("游戏版本表同步失败");
        }
        message.text = "正在加载游戏核心…";
        var download:URLLoader = new URLLoader();
        download.dataFormat = URLLoaderDataFormat.BINARY;
        download.addEventListener(Event.COMPLETE, function (e:Event):void {
            var raw:ByteArray = ByteArray(download.data);
            if (!raw || raw.length <= 7) {
                throw new Error("游戏核心文件无效");
            }
            var swf:ByteArray = new ByteArray();
            // The published file has a seven-byte prefix and a zlib stream.
            swf.writeBytes(raw, 7);
            swf.uncompress();
            coreSwf = swf;
            loadLogin();
        });
        requestAbsolute(download, proxyBase + DLL_PATH);
    }

    private function requestAbsolute(loader:URLLoader, absoluteUrl:String):void {
        var url:URLRequest = new URLRequest(absoluteUrl);
        url.useCache = false;
        loader.addEventListener(IOErrorEvent.IO_ERROR, onError);
        loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, onError);
        loader.load(url);
    }

    private function loadLogin():void {
        message.text = "正在加载登录界面…";
        // Preserve appTest's URL load followed by AIR code import.
        var first:Loader = new Loader();
        first.uncaughtErrorEvents.addEventListener(UncaughtErrorEvent.UNCAUGHT_ERROR, onError);
        first.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
            loginLoader = new Loader();
            loginLoader.uncaughtErrorEvents.addEventListener(UncaughtErrorEvent.UNCAUGHT_ERROR, onError);
            loginLoader.contentLoaderInfo.addEventListener(Event.COMPLETE, onLoginLoaded);
            loginLoader.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, onError);
            var context:LoaderContext = new LoaderContext(false);
            context.allowCodeImport = true;
            loginLoader.loadBytes(LoaderInfo(e.target).bytes, context);
        });
        first.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, onError);
        first.load(new URLRequest("LoginModule.swf"));
    }

    private function onLoginLoaded(event:Event):void {
        var login:Object = loginLoader.content;
        loginContent = loginLoader.content;
        login.success = onLogin;
        login.configureQuickStart(settings.quickStartOptions, settings.setQuickStartStatus);
        login.setXmlInfo(new XML(readText("Server.xml")));
        login.init(proxyBase);
        addChild(loginContent);
        login.layOut(this);
        trace("[launcher] login module attached; waiting for its resources");
        removeChild(message);
    }

    private function onLogin(info:Object):void {
        loginInfo = info;
        settings.enterGame();
        removeChild(loginContent);
        loginContent = null;
        loginLoader.unloadAndStop();
        trace("[launcher] login succeeded; loading DLL");
        var dll:Loader = new Loader();
        dll.contentLoaderInfo.addEventListener(Event.COMPLETE, onDllLoaded);
        dll.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, onError);
        var context:LoaderContext = new LoaderContext(false, ApplicationDomain.currentDomain);
        context.allowCodeImport = true;
        var bytes:ByteArray = coreSwf;
        coreSwf = null;
        dll.loadBytes(bytes, context);
    }

    private function onDllLoaded(event:Event):void {
        var main:Class = ApplicationDomain.currentDomain.getDefinition("com.taomee.seer2.app.MainEntry") as Class;
        var entry:Object = new main();
        entry.setXML(new XML(readText("Server.xml")), new XML(readText("bean.xml")));
        entry.setConfig(false, StaticVersion, proxyBase, false);
        var sceneManager:Class = ApplicationDomain.currentDomain.getDefinition("com.taomee.seer2.core.scene.SceneManager") as Class;
        var sceneEvent:Class = ApplicationDomain.currentDomain.getDefinition("com.taomee.seer2.core.scene.events.SceneEvent") as Class;
        var eventName:String = sceneEvent["SWITCH_COMPLETE"];
        var serverId:uint = uint(loginInfo.serverId);
        var onScene:Function = function (e:Event):void {
            sceneManager["removeEventListener"](eventName, onScene);
            settings.setCurrentServer(serverId);
        };
        sceneManager["addEventListener"](eventName, onScene);
        entry.initialize(this, loginInfo);
        loginInfo = null;
        trace("[launcher] MainEntry.initialize called with rootURL=" + proxyBase);
    }

    private function cleanupLegacyCoreCache():void {
        try {
            var legacy:File = File.applicationStorageDirectory.resolvePath("Seer2CoreDLL.cache");
            if (legacy.exists) legacy.deleteFile();
            var legacyTmp:File = File.applicationStorageDirectory.resolvePath("Seer2CoreDLL.tmp");
            if (legacyTmp.exists) legacyTmp.deleteFile();
        } catch (error:Error) {
        }
    }

    private function readBytes(file:File, offset:uint = 0):ByteArray {
        var stream:FileStream = new FileStream();
        stream.open(file, FileMode.READ);
        stream.position = offset;
        var bytes:ByteArray = new ByteArray();
        stream.readBytes(bytes);
        stream.close();
        return bytes;
    }

    private function readText(path:String):String {
        var bytes:ByteArray = readBytes(File.applicationDirectory.resolvePath(path));
        return bytes.readUTFBytes(bytes.length);
    }

    private function onError(event:Event):void {
        var uncaught:UncaughtErrorEvent = event as UncaughtErrorEvent;
        if (uncaught) {
            uncaught.preventDefault();
            message.text = String(uncaught.error);
        } else {
            message.text = event.toString();
        }
        message.textColor = 0xff7777;
        addChild(message);
        trace("[launcher] ERROR " + message.text);
    }
}
}
