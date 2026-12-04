.pragma library
var keys=["libraries","continue","nextUp","recommended","because","favorites","unwatched","recent"]
var flags={libraries:"showLibraries",continue:"showContinue",nextUp:"showNextUp",recommended:"showRecommended",because:"showBecause",favorites:"showFavorites",unwatched:"showUnwatched",recent:"showRecent"}
function custom(preferences) {
  preferences=preferences || {}
  var rows=preferences.homeOrder
  return Array.isArray(rows)&&rows.length===keys.length&&keys.every(key=>rows.filter(row=>row===key).length===1)
}
function order(preferences) {
  preferences=preferences || {}
  if(custom(preferences))return preferences.homeOrder.slice()
  return preferences.continueFirst===true
    ? ["continue","nextUp","libraries","recommended","because","favorites","unwatched","recent"] : keys.slice()
}
function title(key) {
  return {libraries:"My libraries",continue:"Continue watching",nextUp:"Next Up",recommended:"Recommended for you",because:"Because you watched…",favorites:"Your favorites",unwatched:"Unwatched movies",recent:"Recently added"}[key] || ""
}
