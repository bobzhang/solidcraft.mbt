// Perforation fields: holes the sheet has in its flat and its measured volume and area, and not in
// its body. `perforation_grid` of crates/doc/src/sheet.rs, `SurfaceSheet::perforation_holes` and
// `correct_perforation_properties` of crates/doc/src/sheet_surface_convert.rs, and `hole_masses` of
// crates/feature-sheet-metal/src/flat/perforation.rs, without the moments of inertia.

///|
/// A field over the whole flat.
priv struct Perforation {
  diameter : Double
  pitch : Double
  margin : Double
  square : Bool
  /// How many joints the sheet had when it was made: it keeps clear of those bends.
  joints : Int32
}

///|
/// The most places a field's grid may have (this port's own limit: the original has none).
const MOST_PLACES : Double = 1.0e6

///|
/// What a sheet's perforations take from the measure of its body: the volume less, the area more
/// (less where negative), and the centre of what is taken.
pub(all) struct Perforated {
  count : Int32
  volume : Double
  area : Double
  centre : @values.Vec3
}

///|
/// The sheet with a field of round holes over its flat: in rows `pitch` apart, staggered at 60
/// degrees or `square`, each `margin` (else the diameter) clear of edges, cut-outs and the bends
/// the sheet has now. The body stays as it is; see `Sheet::perforated`.
pub fn Sheet::perforate(
  self : Sheet,
  diameter~ : Double,
  pitch~ : Double,
  margin~ : Double = diameter,
  square~ : Bool = false,
) -> Sheet raise SheetError {
  guard diameter > 0.0 && pitch > diameter && margin >= 0.0 else {
    raise Refused(
      "perforation needs diameter > 0, pitch > diameter and margin >= 0 (diameter \{diameter}, pitch \{pitch}, margin \{margin})",
    )
  }
  guard pitch.is_finite() && margin.is_finite() else {
    raise Refused("invalid perforation physical properties")
  }
  let sheet = self.copy()
  sheet.perforations.push({
    diameter,
    pitch,
    margin,
    square,
    joints: self.joints.length(),
  })
  sheet
}

///|
/// The outline of `l` as short lines, a thousandth of a millimetre off it at most.
fn outline_of(l : @values.Loop2) -> Array[@values.Vec2] {
  let out = []
  for s in l.segs {
    let ps = @geom.seg_polyline(s, 1.0e-3)
    for i in 0..<(ps.length() - 1) {
      out.push(ps[i])
    }
  }
  out
}

///|
fn ring_holds(ring : Array[@values.Vec2], p : @values.Vec2) -> Bool {
  let mut inside = false
  for i, a in ring {
    let b = ring[(i + 1) % ring.length()]
    if (a.y > p.y) != (b.y > p.y) &&
      a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) > p.x {
      inside = !inside
    }
  }
  inside
}

///|
/// The centres of field `p`'s holes over `regions`, clear of `zones`: from the lower left.
fn grid(
  p : Perforation,
  regions : Array[@values.Region2],
  zones : Array[@values.Region2],
) -> Array[@values.Vec2] raise SheetError {
  let clear = p.diameter / 2.0 + p.margin
  let outer = regions.map(r => (outline_of(r.outer), r.holes.map(outline_of)))
  let kept_out = zones.map(z => outline_of(z.outer))
  let segs = []
  let all = []
  let add = (ring : Array[@values.Vec2]) => {
    for i, a in ring {
      segs.push((a, ring[(i + 1) % ring.length()]))
      all.push(a)
    }
  }
  for r in outer {
    add(r.0)
    for h in r.1 {
      add(h)
    }
  }
  for z in kept_out {
    add(z)
  }
  if all.is_empty() {
    return []
  }
  let (lo, hi) = box_of(all)
  let dy = if p.square { p.pitch } else { p.pitch * 3.0.sqrt() / 2.0 }
  let places = ((hi.x - lo.x) / p.pitch + 1.0) * ((hi.y - lo.y) / dy + 1.0)
  guard places <= MOST_PLACES else {
    raise NotCovered("a perforation with more than a million holes")
  }
  let out = []
  let mut row = 0
  while true {
    let y = lo.y + clear + row.to_double() * dy
    if !(y <= hi.y - clear + 1.0e-9) {
      break
    }
    let near = segs.filter(s => {
      fmin(s.0.y, s.1.y) <= y + clear && fmax(s.0.y, s.1.y) >= y - clear
    })
    let shift = if !p.square && row % 2 == 1 { p.pitch / 2.0 } else { 0.0 }
    let mut step = 0.0
    while lo.x + clear + shift + step <= hi.x - clear + 1.0e-9 {
      let c = v2(lo.x + clear + shift + step, y)
      if outer.any(r => ring_holds(r.0, c) && !r.1.any(h => ring_holds(h, c))) &&
        !kept_out.any(z => ring_holds(z, c)) &&
        near.all(s => {
          let d = s.1 - s.0
          let l = d.dot2(d)
          let t = if l > 0.0 {
            fmax(0.0, fmin(1.0, (c - s.0).dot2(d) / l))
          } else {
            0.0
          }
          c.dist2(s.0 + d.scale(t)) >= clear - 1.0e-9
        }) {
        out.push(c)
      }
      step += p.pitch
    }
    row += 1
  }
  out
}

///|
/// What the sheet's perforations take from the measure of its body, as it lies now.
pub fn Sheet::perforated(self : Sheet) -> Perforated raise SheetError {
  let sum : Taken = {
    count: 0,
    volume: 0.0,
    area: 0.0,
    moment: v3(0.0, 0.0, 0.0),
  }
  let none = { count: 0, volume: 0.0, area: 0.0, centre: v3(0.0, 0.0, 0.0), }
  if self.perforations.is_empty() {
    return none
  }
  let t = self.rule.thickness
  let (settled, _) = self.settle()
  let flat = settled.flat()
  let pieces = flat.pieces()
  let places = settled.places()
  let turn = self.reader(flat)
  let regions = union_all(pieces.map(p => p.1)).map(turn)
  // a cylinder through panel `i`'s chart
  let straight = (i : Int32, c : @values.Vec2, r : Double) => {
    let q = at(flat.places, i).inverse().point(c)
    let v = PI * r * r * t
    sum.count += 1
    sum.volume += v
    sum.area += 2.0 * PI * r * t - 2.0 * PI * r * r
    sum.moment = sum.moment +
      at(places, i).point(v3(q.x, q.y, t / 2.0)).scale(v)
  }
  for p in self.perforations {
    let zones = flat.zones
      .filter(z => z.joint < p.joints)
      .map(z => turn(z.region))
    let r = p.diameter / 2.0
    for c in grid(p, regions, zones) {
      let c = self.flat_frame(flat.places).inverse().point(v2(c.x, -c.y))
      if self.unfolded {
        straight(self.laid, c, r)
        continue
      }
      let mut met : (Int32, Zone)? = None
      for k, z in flat.zones {
        if away_from(z.region, c) < r {
          if met is Some(_) {
            raise Refused(
              "not supported yet: a perforation hole two bends reach",
            )
          }
          met = Some((k, z))
        }
      }
      let mut on : Int32? = None
      for q in pieces {
        match (q.0, met) {
          (TabOf(zone~, panel~), Some((k, _))) =>
            if on is None && zone == k && away_from(q.1, c) < r {
              on = Some(panel)
            }
          (OfPanel(i), None) => if on is None && q.1.holds(c) { on = Some(i) }
          _ => ()
        }
      }
      match (on, met) {
        (Some(i), _) => straight(i, c, r)
        (None, Some((_, zone))) =>
          settled.bent_hole(flat, places, zone, c, r, sum)
        (None, None) => raise Refused("invalid perforation physical properties")
      }
    }
  }
  if sum.count == 0 {
    none
  } else {
    {
      count: sum.count,
      volume: sum.volume,
      area: sum.area,
      centre: sum.moment.scale(1.0 / sum.volume),
    }
  }
}

///|
priv struct Taken {
  mut count : Int32
  mut volume : Double
  mut area : Double
  mut moment : @values.Vec3
}

///|
/// Three-point Gauss-Legendre nodes and weights on [-1, 1].
let gauss_3 : Array[(Double, Double)] = [
  (-0.7745966692414834, 5.0 / 9.0),
  (0.0, 8.0 / 9.0),
  (0.7745966692414834, 5.0 / 9.0),
]

///|
let gauss_8 : Array[(Double, Double)] = [
  (-0.9602898564975362, 0.10122853629037626),
  (-0.7966664774136267, 0.22238103445337447),
  (-0.525532409916329, 0.3137066458778873),
  (-0.1834346424956498, 0.362683783378362),
  (0.1834346424956498, 0.362683783378362),
  (0.525532409916329, 0.3137066458778873),
  (0.7966664774136267, 0.22238103445337447),
  (0.9602898564975362, 0.10122853629037626),
]

///|
/// Gauss-Legendre on eight equal panels from `a` to `b`: each node and its weight.
fn gauss_panels(a : Double, b : Double) -> Array[(Double, Double)] {
  let step = (b - a) / 8.0
  let out = []
  for k in 0..<8 {
    let mid = a + step * (k.to_double() + 0.5)
    for n in gauss_8 {
      out.push((mid + step / 2.0 * n.0, n.1 * step / 2.0))
    }
  }
  out
}

///|
/// Adds the hole of radius `r` round `c` that the bend of `zone` runs through: its part in the
/// zone as the bend takes it round, and its parts on the two panels.
fn Sheet::bent_hole(
  self : Sheet,
  flat : Flat,
  places : Array[@geom.Rigid3],
  zone : Zone,
  c : @values.Vec2,
  r : Double,
  sum : Taken,
) -> Unit raise SheetError {
  let t = self.rule.thickness
  let joint = at(self.joints, zone.joint)
  guard joint.kind is Bent(bend) else { raise Broken("a rip with a zone") }
  let start = zone.near.0
  let along = way2(zone.near.0, zone.near.1)
  let left = along.left()
  let across = if (zone.far.0 - start).dot2(left) < 0.0 { -left } else { left }
  let width = (zone.far.0 - start).dot2(across)
  let neutral = width / bend.angle
  guard width > 0.0 && neutral.is_finite() && neutral > 0.0 else {
    raise Broken("a bend of no width")
  }
  let u = (p : @values.Vec2) => (p - start).dot2(along)
  let (ca, cw) = (u(c), (c - start).dot2(across))
  if !(ca - r >= fmax(u(zone.near.0), u(zone.far.0)) &&
    ca + r <= fmin(u(zone.near.1), u(zone.far.1))) {
    raise Refused(
      "not supported yet: a perforation hole across the end of a bend",
    )
  }
  let side = (i : Int32) => {
    let back = at(flat.places, i).inverse()
    let place = at(places, i)
    (p : @values.Vec2, depth : Double) => {
      let q = back.point(p)
      (place.point(v3(q.x, q.y, depth)), 1.0)
    }
  }
  let first = joint.a
  let from = at(flat.places, first.panel).inverse()
  let place = at(places, first.panel)
  let turn = if bend.toward { 1.0 } else { -1.0 }
  let round = (p : @values.Vec2, depth : Double) => {
    let along = (from.point(p) - first.origin).dot2(first.dir)
    let v = (p - start).dot2(across)
    let w = bend.wrap(self.rule, v / neutral, depth)
    let foot = first.point(along) - first.dir.left().scale(w.y)
    let rho = bend.surface_radius(self.rule) - turn * depth
    (place.point(v3(foot.x, foot.y, w.x)), rho / neutral)
  }
  let on_a = side(zone.panels.0)
  let on_b = side(zone.panels.1)
  let place_at = (a : Double, w : Double) => {
    c + along.scale(a - ca) + across.scale(w - cw)
  }
  let angle = (w : Double) => @det.asin(fmax(-1.0, fmin(1.0, (w - cw) / r)))
  let mut volume = 0.0
  let mut faces = 0.0
  let mut walls = 0.0
  let mut moment = v3(0.0, 0.0, 0.0)
  for part in [(cw - r, 0.0, on_a), (0.0, width, round), (width, cw + r, on_b)] {
    let (w0, w1, map) = part
    let w0 = fmax(w0, cw - r)
    let w1 = fmin(w1, cw + r)
    if w1 - w0 <= r * 1.0e-12 {
      continue
    }
    let (s0, s1) = (angle(w0), angle(w1))
    for node in gauss_panels(s0, s1) {
      let (sin, cos) = @det.sin_cos(node.0)
      let w = cw + r * sin
      let dw = node.1 * r * cos
      for x in gauss_3 {
        let da = x.1 * r * cos
        let p = place_at(ca + r * cos * x.0, w)
        for d in gauss_3 {
          let (q, stretch) = map(p, t / 2.0 * (1.0 + d.0))
          let dv = stretch * dw * da * d.1 * t / 2.0
          volume += dv
          moment = moment + q.scale(dv)
        }
        faces += (map(p, 0.0).1 + map(p, t).1) * dw * da
      }
    }
    for span in [(s0, s1), (PI - s1, PI - s0)] {
      for node in gauss_panels(span.0, span.1) {
        let (sin, cos) = @det.sin_cos(node.0)
        let p = place_at(ca + r * cos, cw + r * sin)
        for d in gauss_8 {
          let stretch = map(p, t / 2.0 * (1.0 + d.0)).1
          walls += node.1 *
            r *
            (sin * sin + stretch * cos * (stretch * cos)).sqrt() *
            d.1 *
            t /
            2.0
        }
      }
    }
  }
  guard volume.is_finite() && volume > 0.0 else {
    raise Refused("invalid perforation physical properties")
  }
  sum.count += 1
  sum.volume += volume
  sum.area += walls - faces
  sum.moment = sum.moment + moment
}

///|
/// Takes regions of the flat as laid out to the flat as it is read: in the chart it is laid out
/// from, seen from the sheet's surface.
fn Sheet::reader(
  self : Sheet,
  flat : Flat,
) -> ((@values.Region2) -> @values.Region2 raise SheetError) raise SheetError {
  let back = self.flat_frame(flat.places)
  r => {
    let flip = (l : @values.Loop2) => {
      let segs = l.segs.map(turned_over_seg)
      ({ segs, } : @values.Loop2)
    }
    let r = carried(back, r)
    (
      {
        outer: flip(r.outer).ccw(),
        holes: r.holes.map(h => flip(h).ccw().run_back()),
      } : @values.Region2)
  }
}

///|
/// An edge of the flat seen from the other side of the sheet: mirrored across the chart's x.
fn turned_over_seg(s : @values.Seg2) -> @values.Seg2 {
  let f = (p : @values.Vec2) => v2(p.x, -p.y)
  match s {
    Line(a~, b~) => Line(a=f(a), b=f(b))
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center=f(center), radius~, start=-start, sweep=-sweep)
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=f(p0), p1=f(p1), p2=f(p2), p3=f(p3))
    Conic(a~, apex~, b~, w~) => Conic(a=f(a), apex=f(apex), b=f(b), w~)
    Bezier(ps) => Bezier(ps.map(f))
  }
}
