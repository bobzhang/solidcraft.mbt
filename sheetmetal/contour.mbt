// The contour flange: an open profile pushed out into walls joined by bends. Ported from
// `SurfaceSheet::contour`, `pushed` and `offset_profile` of
// crates/doc/src/sheet_surface_convert.rs and `SheetContour` of crates/doc/src/eval_more.rs.
// An arc between two lines is a bend with the arc's radius; any other a panel of its own, rolled.

///|
/// Where a contour's profile lies across the sheet's thickness.
pub(all) enum Orientation {
  /// On the sheet's surface.
  Side1
  Center
  Side2
}

///|
pub fn Orientation::parse(name : String?) -> Orientation raise SheetError {
  match name {
    None | Some("side1") => Side1
    Some("center") => Center
    Some("side2") => Side2
    Some(_) =>
      raise Refused("contour flange orientation must be center, side1 or side2")
  }
}

///|
/// Below this angle two lines of a profile run on in one (radians).
const SMOOTH : Double = 1.0e-6

///|
/// The profile `segs`, end to end, pushed `distance` out along the plane's normal (both ways where
/// `symmetric`), with a bend at each corner. `flip` puts the material on the profile's left;
/// `reverse` pushes it out of the plane's other side.
pub fn contour(
  rule : Rule,
  plane : @values.Plane,
  segs : Array[@values.Seg2],
  distance~ : Double,
  radius? : Double,
  orientation~ : Orientation = Side1,
  symmetric~ : Bool = false,
  flip~ : Bool = false,
  reverse~ : Bool = false,
  feature~ : String,
  keys~ : Array[String],
) -> Made raise SheetError {
  guard distance > 0.0 && distance.is_finite() else {
    raise Refused("the contour flange distance must be positive")
  }
  if radius is Some(r) {
    guard r >= 0.0 && r < 1.0e4 else {
      raise Refused("the contour flange bend radius must be non-negative")
    }
    guard r > 0.0 else { raise Refused(KNIFE_EDGE) }
  }
  let rule = { ..rule, bend_radius: radius.unwrap_or(rule.bend_radius), }
  rule.check()
  let t = rule.thickness
  guard plane.origin.is_finite() else { raise Broken("a plane nowhere") }
  let (plane, flip) = if reverse {
    (({ ..plane, y: -plane.y, } : @values.Plane), !flip)
  } else {
    (plane, flip)
  }
  guard !segs.is_empty() else {
    raise Refused("a contour flange needs an open profile")
  }
  let mirrored = (p : @values.Vec2) => if reverse { v2(p.x, -p.y) } else { p }
  let drawn : Array[@values.Seg2] = []
  for i, s in segs {
    let s : @values.Seg2 = match s {
      Line(a~, b~) => {
        guard a.dist2(b) > 1.0e-12 else {
          raise Refused("a zero-length line in the contour")
        }
        Line(a=mirrored(a), b=mirrored(b))
      }
      Arc(center~, radius~, start~, sweep~) => {
        guard radius > 0.0 && sweep != 0.0 else {
          raise Refused("a zero-length curve in the contour")
        }
        if reverse {
          Arc(center=mirrored(center), radius~, start=-start, sweep=-sweep)
        } else {
          s
        }
      }
      _ =>
        raise Refused(
          "not supported yet: a contour flange along `\{keys.get(i).unwrap_or("")}`, neither a line nor a circular arc: a free-form panel's flat has no closed form (#15743)",
        )
    }
    for p in [s.start(), s.point_at(0.5), s.end()] {
      guard p.x.is_finite() && p.y.is_finite() else {
        raise Broken("a profile nowhere")
      }
    }
    if drawn.last() is Some(before) && before.end().dist2(s.start()) > 1.0e-5 {
      raise Broken("a contour's curves don't follow each other")
    }
    drawn.push(s)
  }
  let n = drawn.length()
  guard at(drawn, 0).start().dist2(at(drawn, n - 1).end()) > 1.0e-5 else {
    raise Refused("a contour flange needs an open profile")
  }
  for i in 0..<n {
    for j in (i + 2)..<n {
      if !meetings(at(drawn, i), at(drawn, j)).is_empty() {
        raise Refused("a contour flange's profile crosses itself")
      }
    }
  }
  for i in 1..<n {
    let (a, b) = (at(drawn, i - 1), at(drawn, i))
    let of = match (a, b) {
      (Arc(..), _) => i - 1
      (_, Arc(..)) => i
      _ => continue
    }
    if turn_between(a, b) > SMOOTH {
      raise Refused(
        "not supported yet: the arc `\{curve_of(keys.get(of).unwrap_or(""))}` is not tangent to the curve beside it: make it tangent, or draw a line there for a bend (#15576)",
      )
    }
  }
  // the sheet's surface, `depth` before the profile
  let depth = match orientation {
    Side1 => 0.0
    Center => t / 2.0
    Side2 => t
  }
  let surface = shifted(drawn, if flip { -depth } else { depth }, t, flip)
  let normal = plane.normal()
  let (back, width) = if symmetric {
    (normal.scale(-distance), distance * 2.0)
  } else {
    (v3(0.0, 0.0, 0.0), distance)
  }
  let origin = plane.origin + back
  let world = (d : @values.Vec2) => plane.x.scale(d.x) + plane.y.scale(d.y)
  let panels : Array[Panel] = []
  let joints : Array[Joint] = []
  // Where each panel lies folded, and where a roll's flat does.
  let places : Array[@geom.Rigid3] = []
  let flats : Array[@geom.Rigid3?] = []
  // The arc since the last line where that is a bend, and the last panel's end: its anchor, and a
  // line's way there.
  let mut arc : (@values.Seg2, String)? = None
  let mut last : (Anchor, @values.Vec2?)? = None
  let is_line = (i : Int32) => surface.get(i) is Some(Line(..))
  let foot = if flip { width } else { 0.0 }
  for i, s in surface {
    guard keys.get(i) is Some(key) else {
      raise Broken("a contour's curve without a name")
    }
    let made = panels.length()
    let (a, b) = match s {
      Line(a~, b~) => (a, b)
      Arc(center~, radius~, start~, sweep~) => {
        let inward = (sweep < 0.0) != flip
        guard (if inward { radius - t } else { radius }) > 1.0e-9 else {
          raise Refused(
            "a contour arc's radius is no larger than the sheet is thick",
          )
        }
        if is_line(i - 1) && is_line(i + 1) {
          arc = Some((s, key))
          continue
        }
        let on = if inward {
          (start, start + sweep)
        } else {
          (-start, -start - sweep)
        }
        let drum = Drum::of(
          rule,
          {
            origin: origin + world(center),
            axis: normal,
            x: plane.x,
            radius,
            inward,
          },
          (plane.x, plane.y),
          made,
          (fmin(on.0, on.1), fmax(on.0, on.1)),
          width,
          false,
        )
        let neutral = drum.wound.stretch * radius
        let (y0, y1) = (on.0 * neutral, on.1 * neutral)
        panels.push({
          name: (feature + ":", ":" + key),
          region: polygon([
            v2(0.0, fmin(y0, y1)),
            v2(width, fmin(y0, y1)),
            v2(width, fmax(y0, y1)),
            v2(0.0, fmax(y0, y1)),
          ]),
          made: Lined,
          placed: true,
          wound: Some(drum.wound),
        })
        places.push(drum.place)
        flats.push(Some(drum.flat_place))
        let end = (y : Double) => {
          (
            {
              panel: made,
              origin: v2(foot, y),
              dir: v2(if flip { -1.0 } else { 1.0 }, 0.0),
            } : Anchor)
        }
        if last is Some((before, _)) {
          joints.push({
            a: before,
            b: end(y0),
            kind: RunsOn(width, drum.place.then(at(places, made - 1).inverse())),
          })
        }
        last = Some((end(y1), None))
        continue
      }
      _ => raise Broken("a contour along a free curve")
    }
    // measured in space, as the original does: the last digit can decide which wall stays
    let len = (origin + world(a)).dist(origin + world(b))
    panels.push({
      name: (feature + ":", ":" + key),
      region: polygon([
        v2(0.0, 0.0),
        v2(len, 0.0),
        v2(len, width),
        v2(0.0, width),
      ]),
      made: Lined,
      placed: true,
      wound: None,
    })
    let db = way2(a, b)
    let d = unit_of(world(db))
    let start = origin + world(a)
    places.push(
      if flip {
        let y = -normal
        { x: d, y, z: d.cross(y), shift: start + normal.scale(width), }
      } else {
        { x: d, y: normal, z: d.cross(normal), shift: start, }
      },
    )
    flats.push(None)
    let start : Anchor = {
      panel: made,
      origin: v2(0.0, 0.0),
      dir: v2(0.0, 1.0),
    }
    if last is Some((before, None)) {
      joints.push({
        a: before,
        b: start,
        kind: RunsOn(
          width,
          at(places, made).then(at(places, made - 1).inverse()),
        ),
      })
    }
    if last is Some((before, Some(da))) {
      // the material is on the right of the profile, or flipped on its left
      let bend = match arc {
        Some((Arc(radius~, sweep~, ..), key)) => {
          let toward = (sweep < 0.0) != flip
          {
            angle: sweep.abs(),
            radius: if toward {
              radius - t
            } else {
              radius
            },
            toward,
            datum: AtTangents,
            length: width,
            near: (0.0, width),
            far: (0.0, width),
            relief: (Bare, Bare),
            k_factor: Some(ROLL_K),
            // (a contour is one piece, laid out from a flat panel)
            roll: Some({ name: (feature + ":", ":" + key), along: true, }),
            keeps: [],
          }
        }
        _ => {
          let angle = @det.atan2(da.cross2(db).abs(), da.dot2(db))
          guard angle > SMOOTH else {
            raise NotCovered("a contour flange with two lines in one")
          }
          guard angle < PI - 1.0e-6 else {
            raise Refused("a contour flange turns back on itself")
          }
          {
            angle,
            radius: rule.bend_radius,
            toward: db.dot2(da.left()) * (if flip { 1.0 } else { -1.0 }) > 0.0,
            datum: Sharp,
            length: width,
            near: (0.0, width),
            far: (0.0, width),
            relief: (Bare, Bare),
            k_factor: None,
            roll: None,
            keeps: [],
          }
        }
      }
      joints.push({ a: before, b: start, kind: Bent(bend), })
    }
    arc = None
    last = Some(
      ({ panel: made, origin: v2(len, 0.0), dir: v2(0.0, 1.0), }, Some(db)),
    )
  }
  let sheet : Sheet = {
    rule,
    place: at(places, 0),
    panels,
    joints,
    corners: [],
    cuts: [],
    holes: [],
    kept_ends: [],
    corner_reliefs: [],
    bend_reliefs: [],
    loose: [],
    laid: 0,
    laid_by_size: false,
    flat_place: None,
    roots: [],
    beads: [],
    perforations: [],
    unfolded: false,
    crossed: false,
    known: [],
  }
  // laid out from the panel with the most material, of like ones the lowest, a flat one before any
  // roll
  let mut laid = 0
  let places = sheet.places()
  for i, p in sheet.panels {
    let flat = (k : Int32) => at(sheet.panels, k).wound is None
    if flat(i) != flat(laid) {
      if flat(i) {
        laid = i
      }
      continue
    }
    let (now, best) = (p.region.area(), at(sheet.panels, laid).region.area())
    if now > best ||
      (now == best && lies_lower(at(places, i).shift, at(places, laid).shift)) {
      laid = i
    }
  }
  { ..sheet, laid, flat_place: at(flats, laid), }.built(feature, [])
}

///|
/// The neutral line of a roll, which has no bend's K-factor (`ROLL_K` of flat/chart.rs).
const ROLL_K : Double = 0.5

///|
/// The curve a piece of a profile was drawn on: `s3` of `s3.2`.
fn curve_of(key : String) -> String {
  match key.rev_split_once(".") {
    Some((curve, place)) if !place.is_empty() &&
      place.iter().all(c => c is ('0'..<='9')) => curve.to_owned()
    _ => key
  }
}

///|
/// The way a curve runs at its start, or its end.
fn way_at(s : @values.Seg2, end : Bool) -> @values.Vec2 raise SheetError {
  match s {
    Arc(center~, sweep~, ..) => {
      let out = way2(center, if end { s.end() } else { s.start() }).left()
      if sweep < 0.0 {
        out.scale(-1.0)
      } else {
        out
      }
    }
    _ => way2(s.start(), s.end())
  }
}

///|
/// How far a profile turns where `a` ends and `b` starts.
fn turn_between(a : @values.Seg2, b : @values.Seg2) -> Double raise SheetError {
  let (da, db) = (way_at(a, true), way_at(b, false))
  @det.atan2(da.cross2(db).abs(), da.dot2(db))
}

///|
/// An open profile moved `by` to its left (`offset_contour`): its corners where the moved lines
/// meet, an arc's radius less or more by it. Arcs run on into what is beside them. The sheet, `t`
/// thick, lies on its right, or `flip`ped on its left.
fn shifted(
  segs : Array[@values.Seg2],
  by : Double,
  t : Double,
  flip : Bool,
) -> Array[@values.Seg2] raise SheetError {
  if by == 0.0 {
    return segs
  }
  let n = segs.length()
  let ends = [at(segs, 0).start() + way_at(at(segs, 0), false).left().scale(by)]
  for i in 1..<n {
    let (a, b) = (at(segs, i - 1), at(segs, i))
    let (d, e) = (way_at(a, true), way_at(b, false))
    let p = a.end()
    if turn_between(a, b) <= SMOOTH {
      ends.push(p + d.left().scale(by))
      continue
    }
    guard 1.0 + d.dot2(e) > 1.0e-9 else {
      raise Refused("a contour flange turns back on itself")
    }
    guard cross_lines(p + d.left().scale(by), d, p + e.left().scale(by), e)
      is Some(q) else {
      raise NotCovered("a contour flange with two lines in one")
    }
    ends.push(q)
  }
  let last = at(segs, n - 1)
  ends.push(last.end() + way_at(last, true).left().scale(by))
  segs.mapi((i, s) => {
    let (a, b) = (at(ends, i), at(ends, i + 1))
    match s {
      Arc(center~, radius~, start~, sweep~) => {
        let radius = if sweep > 0.0 { radius - by } else { radius + by }
        let inside = if (sweep < 0.0) != flip { radius - t } else { radius }
        guard inside.is_finite() && inside > 1.0e-9 else {
          raise Refused(
            "a contour arc's radius is no larger than the sheet is thick",
          )
        }
        Arc(center~, radius~, start~, sweep~)
      }
      _ => {
        guard (b - a).dot2(way2(s.start(), s.end())) > 1.0e-9 else {
          raise Refused("a contour line is shorter than its shifted corners")
        }
        Line(a~, b~)
      }
    }
  })
}
