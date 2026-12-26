.pragma library

// Squarified treemap: items [{ value, ... }] sorted largest first, laid out in
// w x h. Returns [{ x, y, w, h, item }], areas proportional to value.
function layout(items, w, h) {
  var left = items.filter(function(i) { return i.value > 0 })
  var total = left.reduce(function(s, i) { return s + i.value }, 0)
  var out = []
  if (total <= 0 || w <= 0 || h <= 0) return out
  var k = w * h / total
  var x = 0, y = 0

  // The worst aspect ratio in a strip of these areas along a side.
  function worst(areas, sum, side) {
    var t = sum / side
    return areas.reduce(function(m, a) { var l = a / t; return Math.max(m, l / t, t / l) }, 0)
  }

  while (left.length > 0) {
    var side = Math.min(w, h)
    var strip = [], areas = [], sum = 0
    while (left.length > 0) {
      var a = left[0].value * k
      if (strip.length > 0 && worst(areas.concat([a]), sum + a, side) > worst(areas, sum, side)) break
      strip.push(left.shift()); areas.push(a); sum += a
    }
    var t = sum / side, at = 0
    for (var i = 0; i < strip.length; i++) {
      var l = areas[i] / t
      out.push(w >= h ? { x: x, y: y + at, w: t, h: l, item: strip[i] }
                      : { x: x + at, y: y, w: l, h: t, item: strip[i] })
      at += l
    }
    if (w >= h) { x += t; w -= t } else { y += t; h -= t }
  }
  return out
}
