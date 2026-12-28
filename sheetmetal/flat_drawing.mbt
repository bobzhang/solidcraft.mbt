// What a drawing of the flat needs besides its outline: `bend_infos`, `tear_slits`, `in_material`
// and `perforation_holes` of crates/doc/src/sheet_surface_convert.rs, `tear_slit` of
// crates/feature-sheet-metal/src/flat/slit.rs, `bead_outline` and `bead_note` of its bead.rs.

///|
/// A stretch of a bend's line that has material to bend.
pub(all) struct BendLine {
  /// The bend's number, from 1. The stretches a cut leaves of one bend share it.
  number : Int32
  /// The material of the panel the bend was made on lies on the left of the way from start to end.
  start : @values.Vec2
  end : @values.Vec2
  length : Double
  angle : Double
  radius : Double
  /// Whether it rises to the side the flat is seen from, the sheet's surface.
  up : Bool
  allowance : Double
  /// Its own, where it unfolds by another than the rule's.
  k_factor : Double?
}

///|
/// A formed bead in the flat.
pub(all) struct FlatBead {
  /// Its centreline.
  start : @values.Vec2
  end : @values.Vec2
  /// Four corners, counter-clockwise.
  footprint : Array[@values.Vec2]
  /// Whether it stands up out of the side the flat is seen from.
  up : Bool
  shape : BeadShape
}

///|
/// Where a note `height` high along the bead stands, beside its middle, and its angle: read from
/// left to right or upward.
pub fn FlatBead::note(
  self : FlatBead,
  height : Double,
) -> (@values.Vec2, Double) {
  let along = (self.end - self.start).unit2().unwrap_or(v2(1.0, 0.0))
  let mut angle = @det.atan2(along.y, along.x)
  if angle > PI / 2.0 + 1.0e-9 {
    angle -= PI
  } else if angle <= -(PI / 2.0) + 1.0e-9 {
    angle += PI
  }
  let (sin, cos) = @det.sin_cos(angle)
  let side = v2(-sin, cos)
  (
    (self.start + self.end).scale(0.5) +
    side.scale(self.shape.width / 2.0 + height),
    angle,
  )
}

///|
/// The holes of one perforation in the flat.
pub(all) struct FlatHoles {
  diameter : Double
  centres : Array[@values.Vec2]
}

///|
/// The flat pattern with all that is drawn on it, seen from the sheet's surface.
pub(all) struct FlatDrawing {
  regions : Array[@values.Region2]
  bends : Array[BendLine]
  /// How many bends the sheet has, those with no stretch left on the material too.
  bend_count : Int32
  /// The lines of its rolls, across the material: where each ends, where it starts, and halfway.
  rolls : Array[(@values.Vec2, @values.Vec2)]
  holes : Array[FlatHoles]
  beads : Array[FlatBead]
  /// Cuts without a width, where a bend's end is torn from the panel that runs on.
  slits : Array[(@values.Vec2, @values.Vec2)]
  thickness : Double
  k_factor : Double
}

///|
/// How far off an anchor's end a corner may lie and still count as on it.
const ON_END : Double = 1.0e-9

///|
pub fn Sheet::flat_drawing(self : Sheet) -> FlatDrawing raise SheetError {
  let torn = []
  let (sheet, _) = self.settle(torn_ends=torn)
  let flat = sheet.flat()
  let pattern = self.flat_pattern()
  let read = sheet.reader(flat)
  let back = self.flat_frame(flat.places)
  let point = (p : @values.Vec2) => {
    let q = back.point(p)
    v2(q.x, -q.y)
  }
  let pieces = flat.pieces()
  let bends = []
  let rolls = []
  // a roll's line, where there is material
  let across = (a : @values.Vec2, b : @values.Vec2) => {
    guard (b - a).unit2() is Some(way) else { return }
    let beside = way.left().scale(a.dist2(b) * 1.0e-6)
    for s in stretches(a, b, pattern.regions) {
      let mid = s.0.lerp2(s.1, 0.5)
      let near = [mid, mid + beside, mid - beside].any(p => {
        pattern.regions.any(r => r.holds(p))
      })
      if s.0.dist2(s.1) > 1.0e-9 && near {
        rolls.push(s)
      }
    }
  }
  for i, p in self.panels {
    for l in p.roll_lines() {
      let place = at(flat.places, i)
      across(point(place.point(l.0)), point(place.point(l.1)))
    }
  }
  let mut number = 0
  for k, z in flat.zones {
    if sheet.bend(z.joint) is Some((_, { roll: Some(_), .. })) {
      let (near, far) = (z.near, z.far)
      for
        line in [
          far,
          near,
          (near.0.lerp2(far.0, 0.5), near.1.lerp2(far.1, 0.5)),
        ] {
        across(point(line.0), point(line.1))
      }
      continue
    }
    guard sheet.bend(z.joint) is Some((_, { roll: None, .. } as b)) else {
      continue
    }
    number += 1
    let start = point(z.near.1.lerp2(z.far.1, 0.5))
    let end = point(z.near.0.lerp2(z.far.0, 0.5))
    let tabs = []
    for p in pieces {
      if p.0 is TabOf(zone~, ..) && zone == k {
        tabs.push(read(p.1))
      }
    }
    for s in stretches(start, end, [..pattern.regions, ..tabs]) {
      let mid = s.0.lerp2(s.1, 0.5)
      if s.0.dist2(s.1) <= 1.0e-9 ||
        !pattern.regions.any(r => r.holds(mid)) ||
        tabs.any(r => r.holds(mid)) {
        continue
      }
      bends.push({
        number,
        start: s.0,
        end: s.1,
        length: s.0.dist2(s.1),
        angle: b.angle,
        radius: b.radius,
        up: !b.toward,
        allowance: b.allowance(self.rule),
        k_factor: b.k_factor,
      })
    }
  }
  let holes = []
  for p in self.perforations {
    let zones = flat.zones
      .filter(z => z.joint < p.joints)
      .map(z => read(z.region))
    holes.push({
      diameter: p.diameter,
      centres: grid(p, pattern.regions, zones),
    })
  }
  let beads = self.beads.map(b => {
    let place = at(flat.places, b.panel)
    let on = (p : @values.Vec2) => point(place.point(p))
    // the mirror turns the corners' order round
    let c = b.plan(self.rule.thickness).footprint(b).map(s => on(s.start()))
    {
      start: on(b.a),
      end: on(b.b),
      footprint: [at(c, 0), at(c, 3), at(c, 2), at(c, 1)],
      up: !b.far,
      shape: b.shape,
    }
  })
  let slits = []
  // a tear can run on along an outline: read as the flat is laid out, not as it is shown
  let over = (p : @values.Vec2) => v2(p.x, -p.y)
  let raw = pattern.regions.map(r => charted(r, over, 0.0, true))
  for t in torn {
    if sheet.torn_from(flat, t) is Some((a, b)) {
      for s in stretches(back.point(a), back.point(b), raw) {
        let mid = s.0.lerp2(s.1, 0.5)
        if s.0 != s.1 && raw.any(r => r.holds(mid)) {
          match slits.last() {
            Some((from, to)) if to == s.0 => {
              ignore(slits.pop())
              slits.push((from, s.1))
            }
            _ => slits.push(s)
          }
        }
      }
    }
  }
  let slits = slits.map(s => (over(s.0), over(s.1)))
  {
    regions: pattern.regions,
    bends,
    bend_count: number,
    rolls,
    holes,
    beads,
    slits,
    thickness: self.rule.thickness,
    k_factor: self.rule.k_factor,
  }
}

///|
/// The rulings of a rolled panel where its angle is least and greatest, and halfway between, each
/// across the panel's region: `roll_lines` of crates/doc/src/sheet_surface_convert.rs. The first
/// two are measured a hair inside it.
fn Panel::roll_lines(
  self : Panel,
) -> Array[(@values.Vec2, @values.Vec2)] raise SheetError {
  guard self.wound is Some(wound) else { return [] }
  let (low, high) = box_of_segs(self.region.outer.segs)
  let (from, to) = match wound.form {
    Drum(_, _) => (low.y, high.y)
    Cone(c) => (c.from, c.from + c.sweep)
  }
  let ruling = (y : Double) => {
    match wound.form {
      Drum(_, _) => (v2(low.x - 1.0, y), v2(high.x + 1.0, y))
      Cone(c) => {
        let (sin, cos) = @det.sin_cos(y * c.sin)
        let far = fmax(low.dist2(v2(0.0, 0.0)), high.dist2(v2(0.0, 0.0))) +
          low.dist2(high)
        (v2(0.0, 0.0), v2(cos, sin).scale(far))
      }
    }
  }
  let hair = (to - from) * 1.0e-6
  let out = []
  for
    y in [
      (from, from + hair),
      (to, to - hair),
      ((from + to) / 2.0, (from + to) / 2.0),
    ] {
    let (a, b) = ruling(y.1)
    let inside = stretches(a, b, [self.region]).filter(s => {
      self.region.holds(s.0.lerp2(s.1, 0.5))
    })
    guard inside.get(0) is Some((first, _)) && inside.last() is Some((_, last)) else {
      continue
    }
    let whole = a.dist2(b)
    let (p, q) = ruling(y.0)
    out.push(
      (p.lerp2(q, a.dist2(first) / whole), p.lerp2(q, a.dist2(last) / whole)),
    )
  }
  out
}

///|
/// The way from `a` to `b` cut where the outlines of `regions` cross it.
fn stretches(
  a : @values.Vec2,
  b : @values.Vec2,
  regions : Array[@values.Region2],
) -> Array[(@values.Vec2, @values.Vec2)] raise SheetError {
  let way = b - a
  let whole = way.dot2(way)
  if !(whole > 0.0) {
    return []
  }
  let line : @values.Seg2 = Line(a~, b~)
  let cuts = [0.0, 1.0]
  for r in regions {
    for s in edges_of(r) {
      for p in meetings(line, s) {
        let t = (p - a).dot2(way) / whole
        if t > 0.0 && t < 1.0 {
          cuts.push(t)
        }
      }
    }
  }
  cuts.sort()
  let out = []
  let mut from = 0.0
  for t in cuts {
    if t - from > 1.0e-12 {
      out.push((a.lerp2(b, from), a.lerp2(b, t)))
      from = t
    }
  }
  out
}

///|
/// The tear at an end of a bend, in the flat as it is laid out: from the rule's depth inside the
/// panel that runs on past it, out to the farthest corner of the other's outline on the end.
fn Sheet::torn_from(
  self : Sheet,
  flat : Flat,
  tear : (Int32, Int32, Bool),
) -> (@values.Vec2, @values.Vec2)? {
  let (joint, e, first_runs_on) = tear
  guard self.joints.get(joint) is Some(j) &&
    j.kind is Bent(bend) &&
    flat.zones.iter().find_first(z => z.joint == joint) is Some(z) else {
    return None
  }
  let pick = (p : (Double, Double)) => if e == 0 { p.0 } else { p.1 }
  let end = (p : (@values.Vec2, @values.Vec2)) => if e == 0 { p.0 } else { p.1 }
  let (from, to, ends, along) = if first_runs_on {
    (end(z.near), end(z.far), j.b, pick(bend.far))
  } else {
    (end(z.far), end(z.near), j.a, pick(bend.near))
  }
  guard flat.places.get(ends.panel) is Some(place) &&
    self.panels.get(ends.panel) is Some(panel) &&
    (to - from).unit2() is Some(n) else {
    return None
  }
  let corner = ends.point(along)
  let mut reach : Double? = None
  for s in panel.region.outer.segs {
    let v = s.start()
    if (v - corner).dot2(ends.dir).abs() <= ON_END {
      let x = place.point(v).dot2(n)
      reach = Some(
        match reach {
          Some(y) => fmax(x, y)
          None => x
        },
      )
    }
  }
  guard reach is Some(reach) else { return None }
  let start = from.dot2(n)
  guard reach > start + 1.0e-9 else { return None }
  Some((from - n.scale(self.rule.relief_depth), from + n.scale(reach - start)))
}

///|
/// The floor of a pocket in a panel, in the flat as a drawing shows it.
pub(all) struct FlatFloor {
  region : @values.Region2
  depth : Double
  /// Whether it is open to the face the flat isn't seen from.
  far : Bool
}

///|
/// What its pocket takes.
pub fn FlatFloor::volume(self : FlatFloor) -> Double {
  self.region.area() * self.depth
}

///|
/// The floors along the panels that `body`, this sheet's with its pockets cut, has inside its
/// thickness.
pub fn Sheet::floors(
  self : Sheet,
  body : @brep.Brep,
) -> Array[FlatFloor] raise SheetError {
  self.refuse_wound()
  let t = self.rule.thickness
  let flat = self.settle().0.flat()
  let pieces = flat.pieces()
  let read = self.reader(flat)
  let flanks = flanks_of(body)
  let out = []
  for i, place in self.charts() {
    let inverse = place.inverse()
    let laid = at(flat.places, i)
    let back = laid.inverse()
    let mine = []
    for p in pieces {
      if p.0 == OfPanel(i) || (p.0 is TabOf(panel~, ..) && panel == i) {
        mine.push(carried(back, p.1))
      }
    }
    for k in flanks {
      guard k is Some(k) && k.place.z.dot(place.z).abs() > 1.0 - 1.0e-12 else {
        continue
      }
      let o = inverse.point(k.place.shift)
      if !(o.z > AGREES && o.z < t - AGREES) {
        continue
      }
      let x = inverse.vector(k.place.x)
      let y = inverse.vector(k.place.y)
      let onto = (p : @values.Vec2) => {
        v2(o.x + x.x * p.x + y.x * p.y, o.y + x.y * p.x + y.y * p.y)
      }
      let over = x.x * y.y - x.y * y.x < 0.0
      let r = charted(k.region, onto, @det.atan2(x.y, x.x), over)
      if area_of(minus([r], mine)) > AGREES {
        continue
      }
      // into the material: away from the face it is open to
      let far = k.place.z.dot(place.z) < 0.0
      out.push({
        region: read(carried(laid, r)),
        depth: if far {
          t - o.z
        } else {
          o.z
        },
        far,
      })
    }
  }
  out
}

///|
/// `regions` of a plane parallel to a flat panel, seen through it along the plane's normal, in the
/// flat as a drawing shows it: through the panel nearest the plane of those that hold the first
/// region's inner point. `None` where no panel does.
pub fn Sheet::flat_of(
  self : Sheet,
  plane : @values.Plane,
  regions : Array[@values.Region2],
) -> Array[@values.Region2]? raise SheetError {
  self.refuse_wound()
  guard regions is [first, ..] else { return None }
  let first = @profile.Region2Geom::interior_point(first)
  let flat = self.settle().0.flat()
  let normal = plane.normal()
  let onto = (inverse : @geom.Rigid3, p : @values.Vec2) => {
    let q = inverse.point(
      plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y),
    )
    v2(q.x, q.y)
  }
  let mut best : (Double, Double, Int32, @geom.Rigid3)? = None
  for i, place in self.charts() {
    let region = at(self.panels, i).region
    let inverse = place.inverse()
    if place.z.cross(normal).len() > 1.0e-6 ||
      !region.outer.holds(onto(inverse, first)) {
      continue
    }
    let off = (place.shift - plane.origin).dot(normal).abs()
    let area = region.area()
    if best is Some((d, a, _, _)) && !(off < d || (off == d && area > a)) {
      continue
    }
    best = Some((off, area, i, inverse))
  }
  guard best is Some((_, _, i, inverse)) else { return None }
  let read = self.reader(flat)
  let x = inverse.vector(plane.x)
  let over = x.cross(inverse.vector(plane.y)).z < 0.0
  let out = []
  for r in regions {
    let r = charted(r, p => onto(inverse, p), @det.atan2(x.y, x.x), over)
    out.push(read(carried(at(flat.places, i), r)))
  }
  Some(out)
}

///|
/// `drawing`, this sheet's, with round openings cut through it: each the panel it is in, its centre
/// in the panel's chart and its radius.
pub fn Sheet::opened(
  self : Sheet,
  drawing : FlatDrawing,
  openings : Array[(Int32, @values.Vec2, Double)],
) -> FlatDrawing raise SheetError {
  self.refuse_wound()
  if openings.is_empty() {
    return drawing
  }
  let flat = self.settle().0.flat()
  let read = self.reader(flat)
  let mut regions = drawing.regions
  for o in openings {
    let (panel, center, radius) = o
    let outer : @values.Loop2 = {
      segs: [Arc(center~, radius~, start=0.0, sweep=2.0 * PI)],
    }
    let disc = read(carried(at(flat.places, panel), { outer, holes: [], }))
    // One that reaches no edge, or only touches one, is a cut-out of its own, in place of its bore.
    let mut placed = false
    if disc.outer.segs is [Arc(center=c, ..), ..] {
      let off = (s : @values.Seg2) => @profile.Seg2Geom::distance_to(s, c)
      let bore = (h : @values.Loop2) => {
        h.segs.all(s => {
          s is Arc(center=a, radius=r, ..) &&
          @geom.Vec2Geom::dist(a, c) <= 1.0e-9 &&
          r <= radius + 1.0e-9
        })
      }
      regions = regions.map(r => {
        if placed ||
          !r.outer.holds(c) ||
          !r.outer.segs.all(s => off(s) >= radius - 1.0e-9) {
          return r
        }
        let holes = r.holes.filter(h => !bore(h))
        if holes.any(h => {
            h.holds(c) || h.segs.any(s => off(s) <= radius + 1.0e-9)
          }) {
          return r
        }
        placed = true
        { ..r, holes: [..holes, disc.outer], }
      })
    }
    if !placed {
      regions = minus(regions, [disc])
    }
  }
  { ..drawing, regions, }
}
