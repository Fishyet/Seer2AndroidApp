package {
public class StaticVersion {
    private static var instance:StaticVersion = new StaticVersion();
    public var lastModifiedDate:Date = new Date();

    public static function getInstance():StaticVersion {
        return instance;
    }

    public function getVerURLByNameSpace(path:String):String {
        return path;
    }
}
}
