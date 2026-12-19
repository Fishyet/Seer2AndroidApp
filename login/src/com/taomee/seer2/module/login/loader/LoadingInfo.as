package com.taomee.seer2.module.login.loader {
public class LoadingInfo {


    public var infoVec:Vector.<LoginLoaderInfo>;

    public var loader:LoaderImpl;

    public function LoadingInfo() {
        super();
        this.infoVec = new Vector.<LoginLoaderInfo>();
    }
}
}
