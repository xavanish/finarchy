import QtQuick
import qs.Commons
import "theme" as Commons
import "settings" as Settings

Settings.Card {
  id: root
  objectName: "dashboardInsights"
  required property var overview
  required property var scan
  required property int issueCount
  readonly property var stats: overview.playback || null
  readonly property bool restart: overview.server?.pendingRestart === true
  readonly property bool failedScan: scan.available === true &&
    (scan.lastResult?.status === "Failed" || scan.lastResult?.hasError === true)
  readonly property bool busyScan: scan.available === true && ["Running","Cancelling"].includes(scan.state)
  readonly property bool busyPlayback: !!stats && (stats.playing>0 || stats.paused>0)
  spacing: Style.space(10)
  padding: Style.space(18)

  component Line: Settings.DetailText {
    width: parent.width
    wrapMode: Text.Wrap
    color: Commons.Color.settings.text
    visible: !!text
  }
  Line {
    text: qsTr("Playback snapshot")
    font.pixelSize: Style.space(18)
    font.weight: Font.DemiBold
  }
  Line {
    objectName: "dashboardPlaybackTotals"
    text: root.stats ? qsTr("%1 connected  ·  %2 playing  ·  %3 paused")
      .arg(root.overview.sessionTotal).arg(root.stats.playing).arg(root.stats.paused)
      : qsTr("%1 connected sessions").arg(root.overview.sessionTotal || 0)
    font.weight: Font.DemiBold
  }
  Line {
    objectName: "dashboardPlaybackMethods"
    text: !root.stats ? qsTr("Playback breakdown unavailable.") : !root.stats.playing ? qsTr("No active playback reported.")
      : qsTr("Playing: %1 Direct Play  ·  %2 Direct Stream  ·  %3 transcoding")
          .arg(root.stats.directPlay).arg(root.stats.directStream).arg(root.stats.transcoding)
        + (root.stats.unknown ? qsTr("  ·  %1 method unknown").arg(root.stats.unknown) : "")
  }
  Line {
    objectName: "dashboardTranscodeRate"
    text: !root.stats?.transcoding ? "" : root.stats.ratedTranscodes
      ? qsTr("Reported output: %1 Mb/s across %2 of %3 active transcodes.")
          .arg((root.stats.outputBitrate/1000000).toFixed(2))
          .arg(root.stats.ratedTranscodes).arg(root.stats.transcoding)
      : qsTr("Jellyfin did not report transcode output bitrates.")
  }
  Line {
    objectName: "dashboardVideoAdvice"
    text: !root.stats?.videoEncodes ? "" : qsTr("Jellyfin reports video conversion on %1 active stream(s). If playback stutters, check the device’s transcode reasons below.").arg(root.stats.videoEncodes)
  }
  Line {
    objectName: "dashboardRestartAdvice"
    text: !root.restart ? "" : root.busyPlayback
      ? qsTr("Restart pending. Wait for playing and paused sessions to finish before maintenance.")
      : qsTr("Restart pending. Refresh and check for viewers before maintenance.")
    font.weight: Font.DemiBold
  }
  Line {
    objectName: "dashboardScanAdvice"
    text: root.failedScan ? qsTr("The last library scan reported an error. Review Scheduled tasks before retrying.")
      : root.busyScan && root.stats?.transcoding ? qsTr("A scan is active. Refresh to check whether it overlaps with transcoding. If playback is slow, schedule scans outside viewing hours.") : ""
  }
  Line {
    objectName: "dashboardActivityAdvice"
    text: root.issueCount ? qsTr("%1 warning or error entries in recent activity. Choose Issues only to review them.").arg(root.issueCount) : ""
  }
  Line {
    text: root.overview.receivedAt ? qsTr("Updated %1 · Refresh to check again.")
      .arg(new Date(root.overview.receivedAt).toLocaleString(Qt.locale(),Locale.ShortFormat)) : ""
    font.pixelSize: Style.space(12)
    color: Commons.Color.settings.subtle
  }
}
