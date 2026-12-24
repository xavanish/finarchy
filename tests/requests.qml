import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int step: -3
  property int stage: 0
  property int trackingStep: 0
  property int inboxWrites: 0
  property var pendingMatch
  property var played
  readonly property string sampleDir: Quickshell.env("FINARCHY_TEST_ART")
  function artFile(index) {
    return "file://" + (sampleDir ? sampleDir+"/"+index+".jpg" : Quickshell.env("FINARCHY_TEST_DIR")+"/poster.png")
  }
  function find(item,name) {
    if (item.objectName === name) return item
    for (var child of item.children || []) {
      var found = find(child,name)
      if (found) return found
    }
    return null
  }
  function check(ok,label) {
    if (!ok) { console.error("ERROR: "+label+" step "+step); Qt.quit(); return }
    console.log("PASS: "+label)
  }
  Finarchy.Service {
    id:fixture
    backendEnabled:false; configured:true; ready:true; windowOpen:true
    userId:"one"; server:"https://example.invalid"
    userName:"demo"; seerrScope:"a".repeat(64)
    function call(method,params,callback) {
      if (method==="inbox") {
        if (params.action!=="refresh") test.inboxWrites++
        callback({items:[],unread:0},null)
      }
      if (method==="seerrMatch") {
        test.check(params.kind==="movie" && params.mid===100 && params.jellyfinId==="c".repeat(32),"exact identity passed to Jellyfin")
        test.pendingMatch=callback
      }
    }
    function play(item,fromStart,options) { test.played=item }
    function refresh() {}
  }
  Finarchy.App { id:app; service:fixture; opened:true }
  Binding { target:app.requestsPopup; property:"width"; value:460; when:test.stage===12 || test.stage===13 }
  Binding { target:app.requestsPopup; property:"height"; value:700; when:test.stage===12 || test.stage===13 }
  Timer {
    interval:120;running:true;repeat:true
    onTriggered:{
      var content=app.data[0].contentItem
      var panel=app.requestsPopup
      if (panel.busy) return
      function control(name) {return test.find(panel.contentItem,name)}
      if (test.step===-3) {
        test.find(content,"finarchyRequestsButton").clicked()
      } else if (test.step===-2) {
        test.check(panel.visible,"Home opens Requests")
        test.check(control("seerrLogin").text==="demo" && !control("seerrRemember").checked,"prefill Jellyfin username and default to memory only")
        control("seerrAddress").text=Quickshell.env("FINARCHY_TEST_SEERR")+"/login"
        control("seerrProbe").clicked()
      } else if (test.step===-1) {
        test.check(panel.message.includes("/login"),"browser URL has an actionable correction")
        control("seerrAddress").text=Quickshell.env("FINARCHY_TEST_SEERR")
        control("seerrLocal").clicked()
        test.check(panel.local && !control("seerrLogin").text,"switching to local clears the Jellyfin username")
        control("seerrProbe").clicked()
      } else if (test.step===0) {
        test.check(!panel.local && !control("seerrLocal").enabled && !!panel.connectionInfo,"public probe detects supported login methods")
        test.check(!control("seerrRemember").enabled,"loopback HTTP never offers keyring storage")
        if (Quickshell.env("FINARCHY_TEST_OUTPUT"))
          panel.contentItem.grabToImage(result=>result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/seerr-form.png"))
        control("seerrPassword").text="incorrect"
        control("seerrConnect").clicked()
      } else if (test.step===1) {
        test.check(panel.message.includes("Sign-in failed") && !control("seerrPassword").text
          && control("seerrLogin").text==="demo" && control("seerrAddress").text===Quickshell.env("FINARCHY_TEST_SEERR"),
          "failed sign-in keeps the address and username, clearing the password")
        control("seerrPassword").text="sample"
        control("seerrConnect").clicked()
      } else if(test.step===2) {
        var catalog=control("seerrCatalog")
        if (test.stage===0) {
          test.check(panel.manager && panel.shelves.length===5 && panel.browsing && !control("seerrPassword").text,"session cookie, permissions and discovery")
          test.check(panel.width===panel.parent.width && control("seerrShelf_comingTV").visible,"catalog uses full window with all five shelves")
          test.check(catalog.current.rating==="8.4" && catalog.current.date==="2025-11-02","rating and release date")
          test.check(!catalog.art("https://example.invalid/x.jpg",true) && !catalog.art("/../image.jpg",false)
            && catalog.art("/poster.jpg",false)==="https://image.tmdb.org/t/p/w342/poster.jpg","only fixed TMDB artwork paths")
          panel.artwork=false
          test.check(!catalog.art("/poster.jpg",false),"artwork opt-out suppresses image loads")
          panel.artwork=true
          control("seerrFeature").artSource=test.artFile(0)
          control("seerrPoster_tv_19").artSource=test.artFile(1)
          for (var i=0;i<8;i++) {
            var movie=control("seerrPoster_movie_"+(100+i))
            if (movie) movie.artSource=test.artFile(i+2)
          }
          test.stage=10;return
        } else if (test.stage===10) {
          var poster=control("seerrPoster_movie_100")
          if (control("seerrBackdrop").status!==Image.Ready || test.find(poster,"seerrPosterArtwork").status!==Image.Ready) return
          test.check(test.find(poster,"seerrPosterBadge").width>50,"poster, backdrop and readable status badge")
          if (Quickshell.env("FINARCHY_TEST_OUTPUT"))
            panel.contentItem.grabToImage(result=>result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/seerr-catalog.png"))
          test.stage=11;return
        } else if (test.stage===11) {
          test.stage=12;return
        } else if (test.stage===12) {
          test.check(catalog.compact && catalog.columns>=2 && catalog.contentHeight>catalog.height,"narrow catalog scrolls and reflows")
          if (Quickshell.env("FINARCHY_TEST_OUTPUT"))
            panel.contentItem.grabToImage(result=>result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/seerr-narrow.png"))
          test.stage=13;return
        } else if (test.stage===13) {
          control("seerrFavorite").clicked()
          test.stage=20;return
        } else if (test.stage===20) {
          test.check(control("seerrFavorite").saved && !control("seerrWatchlist").saved,"favorite and watchlist are independent")
          control("seerrWatchlist").clicked()
          test.stage++;return
        } else if (test.stage===21) {
          control("seerrBrowse_watchlist").clicked()
          test.stage++;return
        } else if (test.stage===22) {
          test.check(panel.rows.length===1 && catalog.current.title==="Echo Ridge" && control("seerrWatchlist").saved,"watchlist retrieves fresh series details")
          control("seerrWatchlist").clicked()
          test.stage++;return
        } else if (test.stage===23) {
          test.check(!panel.rows.length && !panel.personal.watchlist.length,"removing the last title clears the list")
          control("seerrBrowse_favorites").clicked()
          test.stage++;return
        } else if (test.stage===24) {
          test.check(catalog.current.mid===19 && control("seerrFavorite").saved,"favorites remain independent")
          control("seerrBrowse_picks").clicked()
          test.stage++;return
        } else if (test.stage===25) {
          test.check(panel.rows.length===1 && catalog.current.title==="Beyond the Ridge" && catalog.current.kind==="tv","recommendations use the favorite and exclude saved titles")
          control("seerrBrowse_calendar").clicked()
          test.stage++;return
        } else if (test.stage===26) {
          test.check(panel.rows.length===2 && catalog.current.mid===19 && control("seerrRelease_0").text.includes("★"),"calendar orders future dates and marks favorites")
          if (Quickshell.env("FINARCHY_TEST_OUTPUT"))
            panel.contentItem.grabToImage(result=>result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/seerr-calendar.png"))
          test.stage=29;return
        } else if (test.stage===29) {
          control("seerrRelease_1").clicked()
          test.check(catalog.current.mid===100 && !test.played && !panel.review,"calendar opens details without playback or requests")
          control("seerrCustomize").clicked()
          control("seerrToggle_comingTV").clicked()
          control("seerrUp_movies").clicked()
          control("seerrSaveRows").clicked()
          test.stage=27;return
        } else if (test.stage===27) {
          test.check(panel.shelves.length===4 && panel.shelves[0].mode==="movies" && !panel.customize,"custom discovery order and hidden feeds")
          control("seerrCustomize").clicked()
          control("seerrUp_trending").clicked()
          control("seerrSaveRows").clicked()
          test.stage++;return
        } else if (test.stage===28) {
          test.stage=1;return
        } else if (test.stage===1) {
          control("seerrNextFeatured").clicked()
          test.check(catalog.current.mid===100 && control("seerrPlay").visible && !control("seerrRequest").visible,"available movie offers playback")
          control("seerrPlay").clicked()
          test.pendingMatch(null,"No match")
          test.check(panel.visible && panel.message==="No match" && !test.played,"missing library match cannot start playback")
          catalog.contentY=200
          control("seerrPoster_movie_101").activated()
          test.check(catalog.selected.mid===101 && !control("seerrRequest").visible,"pending poster opens details without duplicate request")
          control("seerrBackToRow").clicked()
          test.check(!catalog.selected && catalog.current.mid===100 && catalog.contentY===200,"back returns to the previous feature and scroll position")
          control("seerrShowAll_movies").clicked()
          test.stage++;return
        } else if (test.stage===2) {
          test.check(panel.mode==="movies" && panel.rows.length===10 && panel.more,"See all opens a paged grid")
          control("seerrNextPage").clicked()
          test.stage++;return
        }
        test.check(panel.page===2 && !panel.more && panel.rows.length===1,"grid pagination")
        control("seerrSearch").text="TV & film"
        panel.findTitles()
      } else if(test.step===3) {
        test.check(panel.mode==="search" && panel.rows[0].mid===19,"encoded search and media filtering")
        control("seerrRequest").clicked()
      } else if(test.step===4) {
        test.check(panel.review.seasons.join(",")==="2","exclude specials and available seasons")
        control("seerrSeason2").clicked()
        control("seerrConfirm").clicked()
      } else if(test.step===5) {
        test.check(panel.mode==="mine" && panel.rows[0].status==="Pending","season request and personal status")
        panel.browse("queue")
      } else if(test.step===6) {
        test.check(panel.rows[0].canManage,"Seerr manager can review pending requests")
        control("seerrApprove").clicked()
        test.check(panel.review.action==="approve" && panel.review.rid===11,"manager reviews the selected request before approval")
        control("seerrConfirm").clicked()
      } else if(test.step===7) {
        test.check(!panel.rows.length && panel.message==="Request approved.","confirmed approval refreshes queue")
        panel.browse("mine")
      } else if(test.step===8) {
        var tracking=panel.tracking, inbox=app.notificationPopup
        var current=control("seerrCatalog").current
        switch (test.trackingStep++) {
        case 0:
          test.check(current.status==="Approved" && !current.transfers && !tracking.running,"tracking starts off and approval alone has no transfer")
          control("seerrAlerts").clicked()
          return
        case 1:
          test.check(panel.alerts && tracking.running && tracking.interval===30000 && !!tracking.checked && !inbox.unreadCount,"first alert check is a silent baseline")
          control("seerrPoster_tv_19").activated()
          tracking.poll()
          return
        case 2:
          test.check(current.status==="Downloading" && current.percent===62 && current.transfers===1 && current.eta===495,"live selected card counts only the requested season and one copy of a pack")
          var progress=control("seerrTransferProgress")
          test.check(progress.visible && Math.abs(progress.width/progress.parent.width-0.62)<0.001 && control("seerrTransferSummary").text.includes("9 min"),"transfer bar and remaining time")
          test.check(inbox.unreadCount===1 && inbox.unreadItems[0].status==="Downloading","download start appears in the bell")
          if (test.sampleDir) {
            control("seerrFeature").artSource=test.artFile(0)
            control("seerrPoster_tv_19").artSource=test.artFile(1)
          }
          return
        case 3:
          if (Quickshell.env("FINARCHY_TEST_OUTPUT"))
            panel.contentItem.grabToImage(result=>result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/seerr-tracking.png"))
          return
        case 4:
          tracking.poll()
          return
        case 5:
          test.check(current.percent===75 && inbox.unreadCount===1 && inbox.seerrItems[0].percent===75,"percentage changes update the card and bell without another notification")
          var snapshot = {rid:11,mid:19,kind:"tv",status:"Paused",percent:75}
          tracking.receive({changes:[Object.assign({title:"Echo Ridge"},snapshot)],snapshots:[snapshot]})
          tracking.receive({changes:[],snapshots:[Object.assign({},snapshot,{status:"Downloading"})]})
          test.check(inbox.unreadCount===1 && inbox.seerrItems[0].status==="Downloading","resuming a known state refreshes the unread bell entry silently")
          tracking.poll()
          return
        case 6:
          test.check(current.percent===100 && current.status==="Awaiting import" && !control("seerrPlay").visible,"finished transfer remains unplayable until import")
          test.check(inbox.unreadCount===1 && inbox.seerrItems[0].status==="Awaiting import","latest status replaces the previous unread update")
          panel.close()
          return
        case 7:
          test.check(tracking.interval===120000 && tracking.running,"background checks slow down outside My requests")
          fixture.windowOpen=false
          tracking.poll()
          test.check(!tracking.running && !panel.busy,"closed windows cannot trigger tracking")
          fixture.windowOpen=true
          tracking.poll()
          return
        case 8:
          test.check(fixture.notice.includes("Echo Ridge") && inbox.unreadCount===1 && inbox.seerrItems[0].status==="Available","availability notice")
          test.find(content,"finarchyNotificationsButton").clicked()
          return
        case 9:
          if (Quickshell.env("FINARCHY_TEST_OUTPUT"))
            inbox.contentItem.grabToImage(result=>result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/seerr-inbox.png"))
          return
        case 10:
          test.find(inbox.contentItem,"seerrNotification_11").clicked()
          return
        case 11:
          test.check(panel.visible && panel.mode==="track" && current.rid===11 && control("seerrPlay").visible && !test.played,"notification loads fresh personal details without playback")
          test.check(!inbox.unreadCount && !test.inboxWrites && !fixture.notice,"reading a Seerr update leaves Jellyfin unread state untouched")
          tracking.poll()
          return
        case 12:
          test.check(!inbox.unreadCount && !fixture.notice,"read events are not repeated on the next poll")
          tracking.receive({changes:[{rid:11,mid:19,kind:"tv",status:"Failed",title:"Echo Ridge"}],snapshots:[]})
          panel.close()
          inbox.open()
          return
        case 13:
          test.find(inbox.contentItem,"finarchyReadAll").clicked()
          test.check(!inbox.unreadCount && !test.inboxWrites,"mark all read handles a Seerr-only inbox locally")
          inbox.close()
          if (Quickshell.env("FINARCHY_TEST_DESKTOP")) {
            panel.open()
            return
          }
          tracking.receive({changes:[{rid:11,mid:19,kind:"tv",status:"Available",title:"Echo Ridge"}],snapshots:[]})
          break
        case 14:
          test.check(!tracking.desktop.enabled && !tracking.desktop.background,"desktop and background default off")
          control("seerrAlertSettings").clicked()
          control("seerrDesktop").clicked()
          control("seerrAvailableOnly").clicked()
          test.check(control("seerrBackground").visible && control("seerrPrivate").checked,"desktop defaults to private notification text")
          control("seerrBackground").clicked()
          app.finishClose()
          return
        case 15:
          test.check(!app.opened && tracking.running && tracking.interval===120000,"opt-in monitoring continues with the window closed")
          test.heldUpdate={rid:11,mid:19,kind:"tv",status:"Approved",title:"Echo Ridge"}
          tracking.receive({changes:[test.heldUpdate],snapshots:[]})
          test.check(!tracking.desktop.sender && inbox.unreadCount===1,"availability filter leaves approval in the bell")
          test.heldUpdate.status="Available"
          tracking.receive({changes:[test.heldUpdate],snapshots:[]})
          return
        case 16:
          if (!panel.visible) {test.trackingStep--;return}
          test.check(app.opened && panel.mode==="track" && current.rid===11 && !test.played && !inbox.unreadCount,
                     "desktop click reopens fresh personal details without playback")
          control("seerrAlertSettings").clicked()
          control("seerrPrivate").clicked()
          fixture.playing={id:"fixture",type:"Movie",url:"",title:"Fixture"}
          tracking.receive({changes:[test.heldUpdate],snapshots:[]})
          test.check(!tracking.running && !tracking.desktop.sender,"playback suppresses even an in-flight reply")
          fixture.playing=null
          tracking.receive({changes:[test.heldUpdate],snapshots:[]})
          return
        case 17:
          if (!tracking.desktop.sender?.running) {test.trackingStep--;return}
          test.check(!!tracking.desktop.sender,"status notification waiting for an action")
          return
        case 18:
          test.oldSender=tracking.desktop.sender
        }
        fixture.userId="two"
      } else if(test.step===9) {
        test.check(!panel.personal.favorites.length && !panel.personal.feeds.length,"account switch clears list identities and discovery settings")
        if (Quickshell.env("FINARCHY_TEST_DESKTOP")) {
          panel.tracking.desktop.activate(test.oldSender)
          test.check(!panel.tracking.desktop.enabled && !panel.tracking.desktop.sender && !panel.tracking.desktop.background,
                     "account switch retires desktop actions and background consent")
        }
        test.check(!panel.visible && !panel.user && !panel.rows.length && !fixture.notice && !app.notificationPopup.unreadCount && !panel.alerts,"account change clears Seerr session, tracking and notice")
        fixture.seerrScope="b".repeat(64)
        panel.open()
      } else if(test.step===10) {
        test.check(!control("seerrAddress").text,"different account sees no saved address")
        fixture.userId="one"
        fixture.seerrScope="a".repeat(64)
      } else if(test.step===11) {
        panel.open()
      } else if(test.step===12) {
        test.check(control("seerrAddress").text===Quickshell.env("FINARCHY_TEST_SEERR") && !panel.user,"account restores only its own address")
        control("seerrPassword").text="sample"
        control("seerrConnect").clicked()
      } else if(test.step===13) {
        test.check(panel.shelves.length===4 && control("seerrFavorite").saved,"same account restores favorites and row settings after sign-in")
        control("seerrNextFeatured").clicked()
        control("seerrPlay").clicked()
        test.pendingMatch({id:"abc",type:"Movie"},null)
        test.check(!panel.visible && test.played.id==="abc","confirmed Jellyfin match hands off to the player")
        panel.open()
      } else if(test.step===14) {
        test.played=null
        control("seerrPlay").clicked()
        panel.close()
        test.pendingMatch({id:"abc",type:"Movie"},null)
        test.check(!test.played,"closing the page cancels late playback")
        panel.open()
      } else if(test.step===15) {
        control("seerrDisconnect").clicked()
      } else {
        test.check(!panel.user && !panel.rows.length && !control("seerrPassword").text && !!control("seerrAddress").text,
                   "Disconnect ends the session while keeping the address")
        Qt.quit()
      }
      test.step++
    }
  }
  Timer {interval:15000;running:true;onTriggered:{console.error("ERROR: timeout step "+test.step);Qt.quit()}}
  property var heldUpdate
  property var oldSender
}
