import QtQuick
import Quickshell
import Quickshell.Io
import "ui" as Finarchy

ShellRoot {
    id: test
    property int stage: 0
    property int checks: 0
    property int failures: 0
    property double since: Date.now()
    property bool processing: false
    property var oldCallback: null
    property int callCount: 0
    readonly property string fixture: Quickshell.env("FINARCHY_TEST_DIR")
    readonly property string good: "data:image/png;base64,"+Quickshell.env("FINARCHY_TEST_AVATAR")
    readonly property string sameUrl: "file://"+fixture+"/retry-logo.png"
    function verify(ok,label){checks++;console.log((ok?"BRANDING_OK: ":"BRANDING_FAIL: ")+label);if(!ok)failures++}
    function next(value){stage=value;since=Date.now()}
    function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var r=find(c,name);if(r)return r}return null}
    readonly property var image: find(app.data[0].contentItem,"finarchyServerLogo")
    Finarchy.Service {
        id: service
        backendEnabled:false
        windowOpen:true
        property bool fail:false
        property var callbacks:[]
        property int brandingCalls:0
        function call(method,params,callback){
            if(method!=="branding")return
            brandingCalls++
            if(fail)callback({name:"Generated server",logo:"",logoUnavailable:true},"")
            else callbacks=callbacks.concat([callback])
        }
    }
    Finarchy.App {id:app;service:service;opened:true}
    Process {
        id: replacement
        command:["cp",test.fixture+"/poster.png",test.fixture+"/retry-logo.png"]
        onExited:function(code,status){test.verify(code===0,"generated logo replacement completed");service.serverBranding={name:"Generated server",logo:test.sameUrl};test.next(9)}
    }
    Timer {
        interval:100;running:true;repeat:true
        onTriggered:{
            if(test.processing)return
            test.processing=true
            try {
                var elapsed=Date.now()-test.since
                if(elapsed>19000){test.verify(false,"branding stage "+test.stage+" completed before deadline");console.log("BRANDING_DONE checks="+test.checks+" failures="+test.failures);Qt.exit(1);return}
                if(test.stage===0){
                    service.applyStatus({configured:true,server:"https://first.example.invalid",userId:"viewer",userName:"Generated viewer"})
                    service.callbacks.slice(-1)[0]({name:"Generated server",logo:test.good},"");test.next(1)
                }else if(test.stage===1){
                    if(!test.image||test.image.status!==Image.Ready)return
                    test.verify(test.image.visible,"server logo renders in the actual App header")
                    service.serverBranding={name:"Generated server",logo:"file://"+test.fixture+"/poster.png"}
                    test.verify(test.image.visible,"previously ready logo remains visible during replacement decoding")
                    test.next(11)
                }else if(test.stage===11){
                    if(test.image.status!==Image.Ready)return
                    service.serverBranding={name:"Generated server",logo:test.good};test.next(12)
                }else if(test.stage===12){
                    if(test.image.status!==Image.Ready)return
                    service.fail=true;test.callCount=service.brandingCalls;service.refreshBranding();test.next(2)
                }else if(test.stage===2){
                    test.verify(service.serverBranding.logo===test.good&&test.image.status===Image.Ready,"failed refresh preserves the displayed last-good logo")
                    test.next(3)
                }else if(test.stage===3){
                    if(service._brandingRetryPending||service.brandingBusy||service._brandingRetries!==3)return
                    test.verify(service.brandingCalls-test.callCount===4,"automatic recovery has exactly three bounded backoff retries")
                    service.windowOpen=false;service.refreshBranding();test.callCount=service.brandingCalls;test.next(4)
                }else if(test.stage===4){
                    if(elapsed<1400)return
                    test.verify(service.brandingCalls===test.callCount,"closed window does not poll for branding")
                    service.fail=false;service.refreshBranding();service.callbacks.slice(-1)[0]({name:"Generated server",logo:""},"")
                    test.verify(service.serverBranding.logo==="","successful removal of configured artwork clears the old logo")
                    var before=service.brandingCalls;service.windowOpen=true
                    test.verify(service.brandingCalls===before+1,"reopening a window with no logo starts a fresh recovery attempt")
                    service.callbacks.slice(-1)[0]({name:"Generated server",logo:test.good},"")
                    service.refreshBranding();test.oldCallback=service.callbacks.slice(-1)[0]
                    service.applyStatus({configured:true,server:"https://second.example.invalid",userId:"viewer",userName:"Generated viewer"})
                    test.oldCallback({name:"Wrong server",logo:test.good},"")
                    test.verify(!service.serverBranding.logo,"late old-route reply cannot leak the previous logo")
                    service.callbacks.slice(-1)[0]({name:"Generated server",logo:test.good,logoUnavailable:true},"")
                    test.verify(service.serverBranding.logo===test.good,"cached startup logo is usable during network failure")
                    service.refreshBranding();service.callbacks.slice(-1)[0](null,"The server identity changed; branding was not loaded.")
                    test.verify(!service.serverBranding.logo&&!service._brandingRetryPending,"explicit identity mismatch clears artwork and does not retry")
                    service.serverBranding={name:"Generated server",logo:test.sameUrl};test.next(8)
                }else if(test.stage===8){
                    if(!test.image||test.image.status!==Image.Error)return
                    test.verify(!test.image.visible,"real image load failure shows fallback rather than broken artwork")
                    replacement.running=true;test.next(88)
                }else if(test.stage===9){
                    if(!test.image||test.image.status!==Image.Ready)return
                    test.verify(test.image.visible&&test.image.source.toString()===test.sameUrl,"identical-source Reload recovers from a real failed image decode")
                    test.verify(!test.image.cache&&test.image.retainWhileLoading,"header avoids negative pixmap caching and retains its previous picture while loading")
                    app.data[0].contentItem.children[0].grabToImage(function(result){test.verify(result.saveToFile(test.fixture+"/branding.png"),"generated branding preview captured");test.next(10)})
                    test.next(99)
                }else if(test.stage===10){
                    console.log("BRANDING_DONE checks="+test.checks+" failures="+test.failures);Qt.exit(test.failures?1:0)
                }
            } finally {test.processing=false}
        }
    }
}
