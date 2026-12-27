.pragma library
var legacy=["libraries","continue","nextUp","recommended","because","favorites","unwatched","recent"]
var additions=["newEpisodes","released","rediscover"]
var keys=legacy.concat(additions)
var flags={newEpisodes:"showNewEpisodes",released:"showReleased",rediscover:"showRediscover",libraries:"showLibraries",continue:"showContinue",nextUp:"showNextUp",recommended:"showRecommended",because:"showBecause",favorites:"showFavorites",unwatched:"showUnwatched",recent:"showRecent"}
function custom(preferences) {
  preferences=preferences || {}
  var rows=preferences.homeOrder
  if (!Array.isArray(rows)) return false
  var required=rows.length===legacy.length ? legacy : keys
  return rows.length===required.length&&required.every(key=>rows.filter(row=>row===key).length===1)
}
function order(preferences) {
  preferences=preferences || {}
  if(custom(preferences))return preferences.homeOrder.concat(preferences.homeOrder.length===legacy.length ? additions : [])
  return preferences.continueFirst===true
    ? ["continue","nextUp","libraries","recommended","because","favorites","unwatched","recent"].concat(additions) : keys.slice()
}
function title(key) {
  return {newEpisodes:"Continue a Series",released:"Recently Released",rediscover:"Rediscover",libraries:"My libraries",continue:"Continue watching",nextUp:"Next Up",recommended:"Recommended for you",because:"Because you watched…",favorites:"Your favorites",unwatched:"Unwatched movies",recent:"Recently added"}[key] || ""
}
