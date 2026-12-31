// What press-in hardware needs of a sheet: where its bends lie in the flat, and the panel a hole of
// the flat is in. Ported from `hardware_edge_points` of crates/doc/src/sheet_hardware.rs and
// `SurfaceSheet::bends` of crates/doc/src/sheet_surface_convert.rs.

///|
/// The regions of the bends in the flat as a drawing shows it.
pub fn Sheet::bend_zones(
  self : Sheet,
) -> Array[@values.Region2] raise SheetError {
  let sheet = self.settle().0
  let flat = sheet.flat()
  let read = sheet.reader(flat)
  let out = []
  for z in flat.zones {
    out.push(read(z.region))
  }
  out
}

///|
/// The panels' charts as they are now, and in each the place of the point of the flat, as a drawing
/// shows it, that `centre` is: `None` for a panel that has no hole of the circle there.
pub fn Sheet::holes_in_panels(
  self : Sheet,
  circles : Array[(@values.Vec2, Double)],
) -> Array[(@geom.Rigid3, @values.Vec2)?] raise SheetError {
  if circles.is_empty() {
    return []
  }
  let sheet = self.settle().0
  let places = sheet.flat().places
  let laid = self.flat_frame(places).inverse()
  let charts = self.charts()
  let out = []
  for c in circles {
    let (centre, radius) = c
    let on = laid.point(v2(centre.x, -centre.y))
    let mut found = None
    for i, chart in charts {
      let p = at(places, i).inverse().point(on)
      if at(self.panels, i).region.holes.any(h => {
          round_of(h) is Some((q, r)) &&
          q.dist2(p) <= SAME_CIRCLE &&
          (r - radius).abs() <= SAME_CIRCLE
        }) {
        found = Some((chart, p))
        break
      }
    }
    out.push(found)
  }
  out
}

///|
/// The order the original's kernel gives the flat's holes of these circles, placed as a drawing
/// shows it (`canonical`): panel by panel, in each by x and then y of its own chart. `None` where
/// one of them lies in no panel.
pub fn Sheet::panel_order(
  self : Sheet,
  circles : Array[(@values.Vec2, Double)],
) -> Array[Int32]? raise SheetError {
  let sheet = self.settle().0
  let places = sheet.flat().places
  let laid = self.flat_frame(places).inverse()
  let cell = (v : Double) => (v / SAME_CIRCLE).round()
  let keys = []
  for k, c in circles {
    let on = laid.point(v2(c.0.x, -c.0.y))
    let mut found = None
    for i, place in places {
      let p = place.inverse().point(on)
      if at(self.panels, i).region.holes.any(h => {
          round_of(h) is Some((q, r)) &&
          q.dist2(p) <= SAME_CIRCLE &&
          (r - c.1).abs() <= SAME_CIRCLE
        }) {
        found = Some((i, cell(p.x), cell(p.y), k))
        break
      }
    }
    guard found is Some(key) else { return None }
    keys.push(key)
  }
  keys.sort()
  Some(keys.map(key => key.3))
}

///|
/// How far apart two circles may be and still be one (`SAME`).
const SAME_CIRCLE : Double = 1.0e-6

///|
/// The circle a loop is, in one arc or several (`loop_circle`): its centre and radius.
pub fn round_of(l : @values.Loop2) -> (@values.Vec2, Double)? {
  guard l.segs is [Arc(center~, radius~, sweep~, ..), ..] else { return None }
  let mut turned = 0.0
  for s in l.segs {
    guard s is Arc(center=c, radius=r, sweep=by, ..) &&
      c.dist2(center) < 1.0e-9 &&
      (r - radius).abs() < 1.0e-9 &&
      by * sweep > 0.0 else {
      return None
    }
    turned += by
  }
  if (turned.abs() - TAU).abs() < 1.0e-9 {
    Some((center, radius))
  } else {
    None
  }
}
