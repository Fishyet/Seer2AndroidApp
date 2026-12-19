package {
import flash.desktop.NativeApplication;
import flash.display.DisplayObject;
import flash.display.GradientType;
import flash.display.Graphics;
import flash.display.SimpleButton;
import flash.display.Sprite;
import flash.display.StageAlign;
import flash.events.Event;
import flash.events.EventPhase;
import flash.events.IOErrorEvent;
import flash.events.MouseEvent;
import flash.events.SecurityErrorEvent;
import flash.geom.Matrix;
import flash.geom.Point;
import flash.geom.Rectangle;
import flash.net.SharedObject;
import flash.net.URLLoader;
import flash.net.URLRequest;
import flash.net.navigateToURL;
import flash.text.TextField;
import flash.text.TextFieldAutoSize;
import flash.text.TextFormat;

public final class SettingsOverlay extends Sprite {
    [Embed(source="Seer2Title.ttf", fontName="Seer2Title", embedAsCFF="false",
        unicodeRange="U+0020,U+0025,U+0030-0039,U+4E0A,U+4E0B,U+50CF,U+516C,U+5173,U+524D,U+539F,U+53D1,U+53D6,U+542F,U+544A,U+5730,U+5B58,U+5F80,U+620F,U+62A4,U+636E,U+6570,U+65B0,U+663E,U+672C,U+6D41,U+6D88,U+6E05,U+6E38,U+7248,U+73B0,U+753B,U+7545,U+786E,U+793A,U+7A7A,U+7D20,U+7EF4,U+7F13,U+7F6E,U+7FFB,U+8BA4,U+8BBE,U+8F7D,U+91CD,U+95ED,U+5FEB,U+901F,U+52A8,U+7535,U+4FE1,U+7F51,U+901A,U+4FDD,U+5E76,U+7528,U+9760,U+5DE6,U+53F3,U+5C45,U+4E2D")]
    private static const TitleFace:Class;

    private static const CYAN:uint = 0x4CE8F7;
    private static const ICE:uint = 0xD1FBFF;
    private static const MUTED:uint = 0x80D6EB;
    private static const GOLD:uint = 0xFFE57B;
    private static const DANGER:uint = 0xFF7B6B;
    private static const WIDTH:int = 1200;
    private static const HEIGHT:int = 660;
    private static const ENTRY_WIDTH:int = 84;
    private static const ENTRY_HEIGHT:int = 44;
    private static const SCALES:Array = [100, 85, 70, 50, 0];
    private const modal:Sprite = new Sprite();
    private const panel:Sprite = new Sprite();
    private const page:Sprite = new Sprite();
    private const position:SharedObject = SharedObject.getLocal("launcher-settings");
    private const bounds:Rectangle = new Rectangle(0, 0, WIDTH, HEIGHT);
    private var pixelPercent:Number = 100;
    private var entry:SimpleButton;
    private var noticeBadge:SimpleButton;
    private var loginPage:Boolean = true;
    private var down:Point;
    private var offset:Point;
    private var dragged:Boolean;
    private var tab:int = 0;
    private var active:int;
    private var selected:int;
    private var localVersion:String;
    private var latest:String = "";
    private var notice:String = "";
    private var download:String = "";
    private var newer:Boolean;
    private var releaseState:String = "正在读取公告…";
    private var currentServer:uint;
    private var quickStatus:String = "";
    private var confirmingReset:Boolean;
    private var maintenanceState:String = "重启可立即应用待生效的分辨率；清缓存保留账号与设置。";

    public function SettingsOverlay(activeScale:int, resourceBase:String) {
        active = selected = activeScale;
        var descriptor:XML = NativeApplication.nativeApplication.applicationDescriptor;
        localVersion = String(descriptor.child(new QName(descriptor.namespace(), "versionNumber")));
        entry = addButton(this, "设置", 1088, 22, ENTRY_WIDTH, ENTRY_HEIGHT,
            function ():void {
                if (!dragged) open(0);
            });
        entry.addEventListener(MouseEvent.MOUSE_DOWN, beginDrag);
        addEventListener(Event.ADDED_TO_STAGE, mount);
        drawBackdrop();
        modal.addChild(panel);
        panel.x = 240;
        panel.y = 105;
        drawPanel();
        panel.addChild(page);
        modal.visible = false;
        addChild(modal);
        checkRelease(resourceBase);
    }

    public function get quickStartOptions():Object {
        var config:Object = position.data.quickStart;
        return config && config.enabled ? {line: config.line, serverId: config.serverId} : null;
    }

    public function setQuickStartStatus(status:String):void {
        quickStatus = status;
        if (modal.visible && tab == 3) redraw();
    }

    public function setCurrentServer(serverId:uint):void {
        currentServer = serverId;
        quickStatus = "";
        if (modal.visible && tab == 3) redraw();
    }

    public function enterGame():void {
        loginPage = false;
        if (noticeBadge) noticeBadge.visible = false;
        modal.visible = false;
    }

    private function mount(e:Event):void {
        if (parent === stage) stage.addEventListener(Event.ADDED, keepOnTop, false, 0, true);
        measureViewport();
        if (position.data.x is Number && position.data.y is Number) placeEntry(position.data.x, position.data.y);
    }

    private function measureViewport():void {
        var size:Point = NativeBridge.viewport();
        if (!size.x || !size.y) return;
        // 保持 SHOW_ALL；用相同的对齐值计算全窗口在 Stage 坐标中的边界。
        var scale:Number = Math.min(size.x / WIDTH, size.y / HEIGHT);
        bounds.width = size.x / scale;
        bounds.height = size.y / scale;
        var horizontal:int = bounds.width - WIDTH > 1 ? int(position.data.alignHorizontal) : 0;
        var vertical:int = bounds.height - HEIGHT > 1 ? int(position.data.alignVertical) : 0;
        var alignment:String = "";
        if (horizontal) alignment = horizontal < 0 ? StageAlign.LEFT : StageAlign.RIGHT;
        if (vertical) alignment = vertical < 0 ? StageAlign.TOP : StageAlign.BOTTOM;
        if (stage.align != alignment) stage.align = alignment;
        bounds.x = (WIDTH - bounds.width) * (horizontal + 1) / 2;
        bounds.y = (HEIGHT - bounds.height) * (vertical + 1) / 2;
        pixelPercent = Math.min(100, 100 / scale);
    }

    private function drawBackdrop():void {
        var g:Graphics = modal.graphics;
        g.clear();
        g.beginFill(0x030B1B, 0.54);
        g.drawRect(bounds.x, bounds.y, bounds.width, bounds.height);
        g.endFill();
    }

    private function keepOnTop(e:Event):void {
        if (e.target !== this && DisplayObject(e.target).parent === stage) {
            stage.setChildIndex(this, stage.numChildren - 1);
        }
    }

    private function beginDrag(e:MouseEvent):void {
        measureViewport();
        down = new Point(e.stageX, e.stageY);
        offset = new Point(e.stageX - entry.x, e.stageY - entry.y);
        dragged = false;
        stage.addEventListener(MouseEvent.MOUSE_MOVE, moveEntry, true);
        stage.addEventListener(MouseEvent.MOUSE_MOVE, moveEntry);
        stage.addEventListener(MouseEvent.MOUSE_UP, endDrag, true);
        stage.addEventListener(MouseEvent.MOUSE_UP, endDrag);
        stage.addEventListener(Event.MOUSE_LEAVE, endDrag);
    }

    private function moveEntry(e:MouseEvent):void {
        if (e.eventPhase == EventPhase.BUBBLING_PHASE) return;
        var dx:Number = e.stageX - down.x;
        var dy:Number = e.stageY - down.y;
        if (!dragged && dx * dx + dy * dy < 64) return;
        dragged = true;
        placeEntry(e.stageX - offset.x, e.stageY - offset.y);
        e.updateAfterEvent();
    }

    private function endDrag(e:Event):void {
        stage.removeEventListener(MouseEvent.MOUSE_MOVE, moveEntry, true);
        stage.removeEventListener(MouseEvent.MOUSE_MOVE, moveEntry);
        stage.removeEventListener(MouseEvent.MOUSE_UP, endDrag, true);
        stage.removeEventListener(MouseEvent.MOUSE_UP, endDrag);
        stage.removeEventListener(Event.MOUSE_LEAVE, endDrag);
        down = offset = null;
        if (!dragged) return;
        position.data.x = entry.x;
        position.data.y = entry.y;
        position.flush();
    }

    private function placeEntry(x:Number, y:Number):void {
        entry.x = Math.max(bounds.left + 5, Math.min(bounds.right - ENTRY_WIDTH - 5, x));
        entry.y = Math.max(bounds.top + 5, Math.min(bounds.bottom - ENTRY_HEIGHT - 5, y));
    }

    private function drawPanel():void {
        var g:Graphics = panel.graphics;
        plate(g, 0, 0, 720, 450, 18, 0x7794A2, 0x0A2137, 0x040F20);
        plate(g, 7, 7, 706, 436, 14, 0x19465A, 0x07192B, 0x030B1B);
        panel.addChild(label("设置", 236, 17, 248, 40, 32, 0x00FFFF, true, "center"));
        var close:SimpleButton = new SimpleButton(closeFace(0x071315), closeFace(0x233917),
            closeFace(0x030B1B), closeFace(0x071315));
        close.x = 654;
        close.y = 16;
        close.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
            modal.visible = false;
        });
        panel.addChild(close);
        g.lineStyle(1, 0x267491);
        g.moveTo(119, 40);
        g.lineTo(245, 40);
        g.lineTo(256, 30);
        g.lineTo(297, 30);
        g.moveTo(423, 30);
        g.lineTo(464, 30);
        g.lineTo(475, 40);
        g.lineTo(630, 40);
        g.moveTo(27, 126);
        g.lineTo(693, 126);
        g.moveTo(27, 376);
        g.lineTo(693, 376);
        g.lineStyle(2, CYAN, 0.85);
        g.moveTo(16, 48);
        g.lineTo(16, 23);
        g.lineTo(24, 16);
        g.lineTo(87, 16);
        g.moveTo(624, 434);
        g.lineTo(693, 434);
        g.lineTo(704, 422);
        g.lineTo(704, 398);
        for (var i:int = 0; i < 3; i++) {
            g.moveTo(92 + i * 8, 16);
            g.lineTo(97 + i * 8, 22);
        }
        g.lineStyle(1, CYAN, 0.10);
        for (var col:int = 0; col < 3; col++) {
            for (var row:int = 0; row < 2; row++) hex(g, 625 + col * 19, 315 + row * 22 + col % 2 * 11);
        }
    }

    private function open(next:int):void {
        measureViewport();
        drawBackdrop();
        tab = next;
        confirmingReset = false;
        modal.visible = true;
        redraw();
    }

    private function redraw():void {
        page.removeChildren();
        addButton(page, "显示", 27, 71, 124, 44, function ():void {
            open(0);
        }, tab == 0);
        addButton(page, "版本公告", 161, 71, 152, 44, function ():void {
            open(1);
        }, tab == 1);
        addButton(page, "维护", 323, 71, 124, 44, function ():void {
            open(2);
        }, tab == 2);
        addButton(page, "快速启动", 457, 71, 152, 44, function ():void {
            open(3);
        }, tab == 3);
        if (tab == 0) showDisplay();
        else if (tab == 1) showRelease();
        else if (tab == 2) showMaintenance();
        else showQuickStart();
    }

    private function showDisplay():void {
        page.addChild(label("渲染分辨率", 32, 143, 320, 30, 22, CYAN));
        page.addChild(label("流畅档降低内部绘制分辨率，保持画面大小。", 32, 174, 652, 26, 16, MUTED));
        for (var i:int = 0; i < SCALES.length; i++) addScaleOption(SCALES[i], i);
        page.addChild(label("原像素：按 1200×660 绘制，当前设备约 " + pixelPercent.toFixed(1) + "%。",
            32, 254, 656, 24, 15, MUTED));
        page.addChild(label("画面位置", 32, 301, 125, 30, 20, CYAN));
        if (bounds.width - WIDTH > 1) {
            addAlignOptions(true);
        } else if (bounds.height - HEIGHT > 1) {
            addAlignOptions(false);
        } else {
            page.addChild(label("画面已填满，无需调整位置。", 159, 304, 500, 25, 16, MUTED));
        }
        var current:String = "当前：" + scaleName(active);
        var pending:Boolean = active != selected;
        page.addChild(label(current + (pending ? "    下次启动：" + scaleName(selected) + "（已保存）" : "    选档后重启客户端"),
            32, 398, 656, 28, 17, pending ? GOLD : MUTED));
    }

    private function addScaleOption(percent:int, index:int):void {
        var title:String = (percent == 100 ? "原画 " : percent == 70 ? "流畅 " : "") + scaleName(percent);
        addButton(page, title, 32 + index * 133, 204, 124, 43,
            function ():void {
                select(percent);
            }, selected == percent);
    }

    private function addAlignOptions(horizontal:Boolean):void {
        var key:String = horizontal ? "alignHorizontal" : "alignVertical";
        var current:int = int(position.data[key]);
        var names:Array = horizontal ? ["靠左", "居中", "靠右"] : ["靠上", "居中", "靠下"];
        addAlignOption(names[0], key, -1, current);
        addAlignOption(names[1], key, 0, current);
        addAlignOption(names[2], key, 1, current);
        page.addChild(label("立即生效，只移动画面，保留游戏比例。", 159, 342, 500, 23, 15, MUTED));
    }

    private function addAlignOption(title:String, key:String, side:int, current:int):void {
        addButton(page, title, 159 + (side + 1) * 137, 293, 124, 43, function ():void {
            position.data[key] = side;
            position.flush();
            measureViewport();
            placeEntry(entry.x, entry.y);
            drawBackdrop();
            redraw();
        }, side == current);
    }

    private static function scaleName(percent:int):String {
        return percent == 0 ? "原像素" : percent + "%";
    }

    private function select(percent:int):void {
        if (selected == percent) return;
        NativeBridge.select(percent);
        selected = percent;
        redraw();
    }

    private function showRelease():void {
        var versionLine:String = "当前版本  " + localVersion;
        if (latest) versionLine += "     最新版本  " + latest;
        page.addChild(label(versionLine, 32, 145, 650, 30, 21, newer ? GOLD : CYAN));
        var body:TextField = label(notice || (newer ? "新版已发布。" : ""), 32, 194, 648, 135, 17, ICE);
        body.multiline = body.wordWrap = true;
        page.addChild(body);
        if (body.maxScrollV > 1) {
            addButton(page, "上翻", 32, 329, 90, 40, function ():void {
                body.scrollV -= 4;
            });
            addButton(page, "下翻", 132, 329, 90, 40, function ():void {
                body.scrollV += 4;
            });
        }
        page.addChild(label(newer ? "可选更新，关闭此页即可继续游戏。" : releaseState, 32, 398, 467, 25, 16, MUTED));
        if (newer && download) addButton(page, "前往下载", 514, 388, 170, 49,
            function ():void {
                navigateToURL(new URLRequest(download));
            }, true, GOLD);
    }

    private function showQuickStart():void {
        var config:Object = position.data.quickStart || {enabled: false, line: "", serverId: 0};
        page.addChild(label(currentServer ? "当前服务器：" + currentServer + " 号" : "当前服务器：未进入场景",
            32, 144, 650, 32, 22, CYAN));
        page.addChild(label("服务器线路", 32, 198, 110, 28, 17, ICE));
        var line:String = config.line;
        var tel:SimpleButton = addButton(page, "电信", 156, 190, 122, 42,
            function ():void {
                selectLine("tel");
            }, line == "tel");
        var cnc:SimpleButton = addButton(page, "网通", 288, 190, 122, 42,
            function ():void {
                selectLine("cnc");
            }, line == "cnc");
        var status:TextField = label(quickStatus || "主账号：最近一次手动登录且记住密码的账号。",
            32, 397, 656, 32, 16, MUTED);

        function selectLine(value:String):void {
            line = value;
            tel.alpha = value == "tel" ? 1 : 0.65;
            cnc.alpha = value == "cnc" ? 1 : 0.65;
        }

        selectLine(line);
        page.addChild(label("服务器序号", 32, 251, 110, 28, 17, ICE));
        var server:TextField = label(config.serverId ? String(config.serverId) : "",
            156, 243, 122, 39, 21, ICE);
        server.type = "input";
        server.restrict = "0-9";
        server.maxChars = 5;
        server.selectable = server.mouseEnabled = true;
        server.border = server.background = true;
        server.borderColor = 0x267491;
        server.backgroundColor = 0x071D32;
        page.addChild(server);
        page.addChild(label("留空选第一台；指定服不在列表时也选第一台。", 290, 252, 388, 25, 15, MUTED));
        addButton(page, "保存并启用", 156, 303, 166, 48, function ():void {
            if (!line) {
                status.text = "请选择电信或网通。";
                return;
            }
            var id:uint = uint(server.text);
            if (server.text.length && (!id || id > 65535)) {
                status.text = "请输入有效的服务器序号，或留空。";
                return;
            }
            position.data.quickStart = {enabled: true, line: line, serverId: id};
            position.flush();
            quickStatus = "快速启动已开启，下次启动生效。";
            open(3);
        }, Boolean(config.enabled));
        addButton(page, "关闭快速启动", 334, 303, 176, 48, function ():void {
            config.enabled = false;
            position.data.quickStart = config;
            position.flush();
            quickStatus = "下次启动走手动登录。";
            open(3);
        }, !config.enabled);
        page.addChild(status);
    }

    private function showMaintenance():void {
        var stats:Object = NativeBridge.cacheStats();
        page.addChild(label("客户端维护", 32, 146, 320, 30, 22, CYAN));
        page.addChild(label(
            "磁盘资源缓存：已缓存 " + stats.files + " 个文件，共 " + formatBytes(Number(stats.bytes))
            + "（本次命中 " + stats.hits + " / 回源 " + stats.fetches + "）",
            32, 186, 656, 27, 16, MUTED));

        addButton(page, "关闭游戏", 32, 228, 152, 50, function ():void {
            confirmingReset = false;
            maintenanceState = "正在关闭客户端…";
            redraw();
            NativeBridge.closeApp();
        });

        addButton(page, "重启游戏", 198, 228, 152, 50, function ():void {
            confirmingReset = false;
            maintenanceState = "正在重启客户端…";
            redraw();
            NativeBridge.restartApp();
        }, active != selected, active != selected ? GOLD : CYAN);

        addButton(page, "清空缓存", 364, 228, 152, 50, function ():void {
            confirmingReset = false;
            var deleted:int = NativeBridge.clearCache();
            maintenanceState = deleted > 0
                ? "已清空 " + deleted + " 个资源缓存文件（账号与设置已保留）。"
                : "当前没有可清理的资源缓存。";
            redraw();
        });

        addButton(page, "清空本地数据", 530, 228, 152, 50, function ():void {
            confirmingReset = true;
            redraw();
        }, confirmingReset, DANGER);

        if (confirmingReset) {
            page.addChild(label("确认清空全部本地数据？将删除保存的账号、设置与缓存并关闭客户端。",
                32, 294, 656, 25, 15, GOLD));
            addButton(page, "确认清空", 32, 324, 156, 42, function ():void {
                if (!NativeBridge.clearAppData()) {
                    confirmingReset = false;
                    maintenanceState = "清空本地数据失败，请在系统应用设置中手动清除。";
                    redraw();
                }
            }, true, DANGER);
            addButton(page, "取消", 204, 324, 120, 42, function ():void {
                confirmingReset = false;
                redraw();
            });
        } else {
            var explanation:TextField = label("", 32, 302, 656, 46, 15, MUTED);
            explanation.multiline = explanation.wordWrap = true;
            explanation.autoSize = TextFieldAutoSize.LEFT;
            explanation.text = "清空缓存：删除游戏核心和已下载资源，保留账号和设置。\r清空本地数据：恢复初次安装状态。";
            page.addChild(explanation);
        }

        page.addChild(label(maintenanceState, 32, 398, 656, 26, 16,
            confirmingReset ? GOLD : MUTED));
    }

    private static function formatBytes(bytes:Number):String {
        if (isNaN(bytes) || bytes <= 0) return "0 KB";
        if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + " KB";
        return (bytes / (1024 * 1024)).toFixed(1) + " MB";
    }

    private function checkRelease(base:String):void {
        var loader:URLLoader = new URLLoader();
        loader.addEventListener(Event.COMPLETE, function (e:Event):void {
            try {
                var data:Object = JSON.parse(String(loader.data));
                if (!(data.latestVersion is String) || !/^\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(data.latestVersion)) {
                    throw new Error("invalid latestVersion");
                }
                latest = data.latestVersion;
                notice = data.notice is String ? data.notice : "";
                download = data.downloadUrl is String && /^https:\/\/[^\/\s]+/i.test(data.downloadUrl) ? data.downloadUrl : "";
                newer = versionKey(latest) > versionKey(localVersion);
                releaseState = newer ? "发现新版" : "已是最新版本";
                if (newer || notice) showNoticeBadge();
                refreshRelease();
            } catch (error:Error) {
                releaseUnavailable(error.message);
            }
        });
        loader.addEventListener(IOErrorEvent.IO_ERROR, function (e:IOErrorEvent):void {
            releaseUnavailable(e.text);
        });
        loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, function (e:SecurityErrorEvent):void {
            releaseUnavailable(e.text);
        });
        var request:URLRequest = new URLRequest(base + "config/android-release.json?t=" + new Date().time);
        request.useCache = false;
        loader.load(request);
    }

    private function releaseUnavailable(detail:String):void {
        trace("[launcher] android release: " + detail);
        releaseState = "暂未取得公告，可继续游戏。";
        refreshRelease();
    }

    private function showNoticeBadge():void {
        if (!loginPage) return;
        noticeBadge = addButton(this, newer ? "发现新版" : "公告", 892, 22, 152, 44,
            function ():void {
                open(1);
            }, true, newer ? GOLD : CYAN);
        setChildIndex(entry, numChildren - 1);
        setChildIndex(modal, numChildren - 1);
    }

    private function refreshRelease():void {
        if (modal.visible && tab == 1) redraw();
    }

    private static function versionKey(version:String):Number {
        var part:Array = version.split(".");
        return Number(part[0]) * 1000000 + Number(part[1]) * 1000 + Number(part[2]);
    }

    private static function addButton(parent:Sprite, title:String, x:Number, y:Number, width:Number,
                                      height:Number, action:Function, selected:Boolean = false, color:uint = CYAN):SimpleButton {
        var button:SimpleButton = new SimpleButton(
            buttonFace(title, width, height, selected, false, false, color),
            buttonFace(title, width, height, selected, true, false, color),
            buttonFace(title, width, height, selected, false, true, color),
            buttonFace("", width, height, selected, false, false, color));
        button.x = x;
        button.y = y;
        button.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
            action();
        });
        parent.addChild(button);
        return button;
    }

    private static function buttonFace(title:String, w:Number, h:Number, on:Boolean, over:Boolean,
                                       down:Boolean, color:uint):Sprite {
        var face:Sprite = new Sprite();
        var g:Graphics = face.graphics;
        plate(g, 0, 0, w, h, 9, on || over ? color : 0x267491,
            down ? 0x071D32 : on || over ? 0x22596C : 0x203848, down ? 0x030B1B : 0x071D32);
        g.lineStyle(1, color, over ? 0.95 : 0.42);
        g.moveTo(12, 5);
        g.lineTo(w - 13, 5);
        g.beginFill(color, on ? 1 : 0.45);
        g.moveTo(9, h * 0.5);
        g.lineTo(15, h * 0.5 - 4);
        g.lineTo(15, h * 0.5 + 4);
        g.lineTo(9, h * 0.5);
        g.endFill();
        if (title) {
            var size:int = h > 55 ? 25 : 19;
            face.addChild(label(title, 12, (h - size - 7) / 2 + (down ? 1 : 0),
                w - 24, size + 9, size, color, title != "X", "center"));
        }
        return face;
    }

    private static function closeFace(fill:uint):Sprite {
        var face:Sprite = new Sprite();
        var g:Graphics = face.graphics;
        g.lineStyle(1.5, 0x99FF00);
        g.beginFill(fill);
        g.drawRect(0, 0, 42, 42);
        g.endFill();
        g.lineStyle(3, 0x99FF00);
        g.moveTo(12, 12);
        g.lineTo(30, 30);
        g.moveTo(30, 12);
        g.lineTo(12, 30);
        return face;
    }

    private static function label(value:String, x:Number, y:Number, w:Number, h:Number,
                                  size:int, color:uint, art:Boolean = false, align:String = "left"):TextField {
        var t:TextField = new TextField();
        t.embedFonts = art;
        t.defaultTextFormat = new TextFormat(art ? "Seer2Title" : "_sans", size, color, !art && size >= 20,
            null, null, null, null, align);
        t.text = value;
        t.x = x;
        t.y = y;
        t.width = w;
        t.height = h;
        t.selectable = false;
        t.mouseEnabled = false;
        if (art) t.transform.matrix = new Matrix(1, 0, -0.265, 1, x + size * 0.13, y);
        return t;
    }

    private static function plate(g:Graphics, x:Number, y:Number, w:Number, h:Number, cut:Number,
                                  edge:uint, top:uint, bottom:uint):void {
        var m:Matrix = new Matrix();
        m.createGradientBox(w, h, Math.PI / 2, x, y);
        g.lineStyle(1, edge);
        g.beginGradientFill(GradientType.LINEAR, [top, bottom], [1, 1], [0, 190], m);
        g.moveTo(x + cut, y);
        g.lineTo(x + w - cut, y);
        g.lineTo(x + w, y + cut);
        g.lineTo(x + w, y + h - cut);
        g.lineTo(x + w - cut, y + h);
        g.lineTo(x + cut, y + h);
        g.lineTo(x, y + h - cut);
        g.lineTo(x, y + cut);
        g.lineTo(x + cut, y);
        g.endFill();
    }

    private static function hex(g:Graphics, x:Number, y:Number):void {
        g.moveTo(x + 12, y);
        for (var i:int = 1; i <= 6; i++) {
            var angle:Number = i * Math.PI / 3;
            g.lineTo(x + 12 * Math.cos(angle), y + 12 * Math.sin(angle));
        }
    }
}
}
