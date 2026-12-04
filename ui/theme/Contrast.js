.pragma library

// WCAG sRGB luminance, after compositing alpha against the known app surface.
function over(color, background) {
    return Qt.rgba(color.r * color.a + background.r * (1-color.a),
                   color.g * color.a + background.g * (1-color.a),
                   color.b * color.a + background.b * (1-color.a), 1)
}
function linear(channel) {
    return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4)
}
function luminance(color) {
    return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
}
function ratio(color, background) {
    var a=luminance(over(color,background)), b=luminance(background)
    return (Math.max(a,b)+0.05)/(Math.min(a,b)+0.05)
}
function mix(a,b,t) {
    return Qt.rgba(a.r+(b.r-a.r)*t,a.g+(b.g-a.g)*t,a.b+(b.b-a.b)*t,1)
}
function readable(candidate, foreground, background, minimum) {
    var color=over(candidate,background)
    var black=Qt.rgba(0,0,0,1),white=Qt.rgba(1,1,1,1)
    // Some middle-grey surfaces cannot reach 5:1 with either endpoint.
    minimum=Math.min(minimum,Math.max(ratio(black,background),ratio(white,background)))
    if(ratio(color,background)>=minimum)return candidate
    var target=over(foreground,background)
    if(ratio(target,background)<minimum){
        target=ratio(black,background)>ratio(white,background)?black:white
    }
    // Retain as much of the theme's original colour as possible, not a fixed grey.
    var low=0,high=1
    for(var i=0;i<24;i++){
        var middle=(low+high)/2
        if(ratio(mix(color,target,middle),background)>=minimum)high=middle
        else low=middle
    }
    return mix(color,target,high)
}
