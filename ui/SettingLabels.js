.pragma library

function label(field) {
  const names = {
    AudioLanguagePreference: qsTr("Audio language"),
    SubtitleLanguagePreference: qsTr("Subtitle language"),
    SubtitleMode: qsTr("Show subtitles"),
    RememberSubtitleSelections: qsTr("Remember subtitle selections"),
    RememberAudioSelections: qsTr("Remember audio selections"),
    PlayDefaultAudioTrack: qsTr("Prefer the default audio track"),
    EnableNextEpisodeAutoPlay: qsTr("Play the next episode automatically")
  }
  return field.label || names[field.key] || field.key.replace(/([a-z0-9])([A-Z])/g,"$1 $2").replace(/([A-Z])([A-Z][a-z])/g,"$1 $2")
}
