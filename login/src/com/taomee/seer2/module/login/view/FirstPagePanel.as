package com.taomee.seer2.module.login.view
{
import com.taomee.seer2.module.login.agent.LoaderAgent;
import com.taomee.seer2.module.login.event.LoginEvent;
import com.taomee.seer2.module.login.util.DomainUtil;
import com.taomee.seer2.module.login.util.LoginStatistics;

import flash.display.MovieClip;
import flash.display.Sprite;
import flash.display.Stage;
import flash.events.Event;
import flash.system.ApplicationDomain;

public class FirstPagePanel extends Sprite
   {

       
      
      private var _firstPageMc:MovieClip;
      
      private var _domain:ApplicationDomain;
      
      private var _isAutoRegister:Boolean;

      private var _downMC:MovieClip;

      private var _firstPageStr:String;

      public function FirstPagePanel()
      {
         super();
         this._firstPageStr = this.getCurPageStr();
         LoaderAgent.addEventListener(this._firstPageStr,this.onLoadFirstPage);
         LoaderAgent.loadDomain(this._firstPageStr);
      }
      
      private function getCurPageStr() : String
      {
         return "firstPage";
      }
      
      private function onLoadFirstPage(param1:Event) : void
      {
         LoaderAgent.removeEventListner(this._firstPageStr,this.onLoadFirstPage);
         this._domain = LoaderAgent.getDomain(this._firstPageStr);
         this.initialize();
      }
      
      private function initialize() : void
      {
         this.createChildren();
         this.initEventListener();
         LoginStatistics.sendAccountNovice(LoginStatistics.openFirstPage,"0");
      }
      
      public function layOut(param1:Sprite) : void
      {
         if(this._downMC)
         {
            this._downMC.scaleX = param1.width / 1200;
            this._downMC.scaleY = param1.height / 660;
            this._downMC.x = param1.width / 2;
            this._downMC.y = param1.height;
         }
      }
      
      private function createChildren() : void
      {
         this._firstPageMc = DomainUtil.getMovieClip("FirstPageUI",this._domain);
         addChild(this._firstPageMc);
         this._downMC = this._firstPageMc["downMC"];
         this.layOut((this.parent as LoginModule).rootSprite);
      }

      
      private function initEventListener() : void
      {
         this._firstPageMc.addEventListener("start",this.onLoginStart);
      }

      private function closeEventListener() : void
      {
         this._firstPageMc.removeEventListener("start",this.onLoginStart);
      }
      
      private function onLoginStart(param1:Event) : void
      {
         LoginStatistics.newSendNovice("基本数据","-1","首页按钮点击","开始按钮点击");
         dispatchEvent(new LoginEvent(LoginEvent.LOGIN_START));
      }

      
      public function isAutoRegister() : Boolean
      {
         return this._isAutoRegister;
      }
      
      public function dispose() : void
      {
         this.removeChild(this._firstPageMc);
         this.closeEventListener();
         this._firstPageMc = null;
         this._domain = null;
      }
   }
}
