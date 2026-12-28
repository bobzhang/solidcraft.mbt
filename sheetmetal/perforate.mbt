// Perforation fields: holes the sheet has in its flat and its measured volume and area, and in its
// body only where the field is cut into the solid. `perforation_grid` of crates/doc/src/sheet.rs, `SurfaceSheet::perforation_holes` and
// `correct_perforation_properties` of crates/doc/src/sheet_surface_convert.rs, and `hole_masses` of
// `cut_holes` of crates/feature-sheet-metal/src/flat/perforation.rs, without the moments of inertia.

///|
/// A field of holes.
priv struct Perforation {
  diameter : Double
  pitch : Double
  margin : Double
  square : Bool
  /// How many joints the sheet had when it was made: it keeps clear of those bends.
  joints : Int32
  /// It lies within these regions of the flat as it is read (`Sheet::reader`); none: all over it.
  outline : Array[@values.Region2]?
  /// The step that made it, "F7".
  feature : String
  /// Its holes through flat panels are in the body.
  model : Bool
  /// They are kept out of it for now (`Sheet::without_bores`).
  held : Bool
}

///|
/// A hole of a perforation in the sheet's body: the piece of the flat it goes through, and where.
priv struct Bore {
  piece : Int32
  centre : @values.Vec2
  radius : Double
  feature : String
}

///|
/// Its edge in the flat as two half circles, clockwise.
fn Bore::outline(self : Bore) -> Array[@values.Seg2] {
  let half = (start : Double) => {
    @values.Seg2::Arc(center=self.centre, radius=self.radius, start~, sweep=-PI)
  }
  [half(2.0 * PI), half(PI)]
}

///|
/// How near a hole in the body may come to another field's or a bead's outline and be clear of it.
const TOUCH : Double = 1.0e-6

///|
/// The least margin of a field cut into the solid: no hole touches an edge or a bend there.
pub const LEAST_BORE_MARGIN : Double = 0.01

///|
/// The most holes in one body, as in the original.
const MOST_BORES : Int32 = 40_000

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
/// the sheet has now. The body stays as it is (see `Sheet::perforated`), or with `model` has the
/// holes that go through flat panels when it is next built. With `outline`, from
/// `perforation_outline`, the field lies within that, clear of its edges too. `feature` is the step that asks, "F7".
pub fn Sheet::perforate(
  self : Sheet,
  diameter~ : Double,
  pitch~ : Double,
  margin~ : Double = diameter,
  square~ : Bool = false,
  outline? : Array[@values.Region2],
  model~ : Bool = false,
  feature~ : String = "",
) -> Sheet raise SheetError {
  self.refuse_wound()
  guard diameter > 0.0 && pitch > diameter && margin >= 0.0 else {
    raise Refused(
      "perforation needs diameter > 0, pitch > diameter and margin >= 0 (diameter \{diameter}, pitch \{pitch}, margin \{margin})",
    )
  }
  guard pitch.is_finite() && margin.is_finite() else {
    raise Refused("invalid perforation physical properties")
  }
  guard !model || margin >= LEAST_BORE_MARGIN else {
    raise Refused(
      "a perforation cut into the solid keeps its holes clear of the sheet's edges, cut-outs and bends: give it a margin of at least \{LEAST_BORE_MARGIN} mm (margin \{margin})",
    )
  }
  let sheet = self.copy()
  sheet.perforations.push({
    diameter,
    pitch,
    margin,
    square,
    joints: self.joints.length(),
    outline,
    feature,
    model,
    held: false,
  })
  sheet
}

///|
/// The closed `regions` of a sketch in `plane` as the outline of a field: read through each flat
/// panel that has the plane in it, face to face, and cut to that panel. None where no panel's
/// material lies in them.
pub fn Sheet::perforation_outline(
  self : Sheet,
  plane : @values.Plane,
  regions : Array[@values.Region2],
) -> Array[@values.Region2] raise SheetError {
  let (sheet, _) = self.settle()
  let flat = sheet.flat()
  let pieces = flat.pieces()
  let read = self.reader(flat)
  let normal = plane.normal()
  let t = self.rule.thickness
  let out = []
  let mut found = false
  for i, frame in sheet.charts() {
    let z = (plane.origin - frame.shift).dot(frame.z)
    if frame.z.cross(normal).len() > 1.0e-6 ||
      !(z >= -1.0e-6 && z <= t + 1.0e-6) {
      continue
    }
    found = true
    let back = frame.inverse()
    let place = at(flat.places, i)
    let map = (p : @values.Vec2) => {
      let q = back.point(plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y))
      v2(q.x, q.y)
    }
    let x = back.vector(plane.x)
    let turn = @det.atan2(x.y, x.x)
    let over = normal.dot(frame.z) < 0.0
    let drawn = regions.map(r => carried(place, charted(r, map, turn, over)))
    for p in pieces {
      if p.0 == OfPanel(i) {
        for r in drawn {
          out.append(common(p.1, r).map(read))
        }
      }
    }
  }
  guard found else {
    raise Refused(
      "the perforation's outline sketch must lie on a face of the sheet",
    )
  }
  out
}

///|
/// Whether a perforation is cut into its body.
pub fn Sheet::has_bores(self : Sheet) -> Bool {
  self.perforations.any(p => p.model)
}

///|
/// Whether its body is built without them.
pub fn Sheet::holds_bores(self : Sheet) -> Bool {
  self.perforations.any(p => p.held)
}

///|
/// The sheet whose body is built without the holes of perforations, which `with_bores` gives back:
/// what a later step's tools cut, the fields being laid out over what that leaves.
pub fn Sheet::without_bores(self : Sheet) -> Sheet {
  { ..self, perforations: self.perforations.map(p => { ..p, held: true, }), }
}

///|
pub fn Sheet::with_bores(self : Sheet) -> Sheet {
  { ..self, perforations: self.perforations.map(p => { ..p, held: false, }), }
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
  let within = p.outline.map(rs => {
    rs.map(r => (outline_of(r.outer), r.holes.map(outline_of)))
  })
  // The rows and columns span the flat, or the outline's part of it.
  let (lo, hi) = match within {
    None => (lo, hi)
    Some([]) => return []
    Some(rs) => {
      all.clear()
      for r in rs {
        add(r.0)
        for h in r.1 {
          add(h)
        }
      }
      let (from, to) = box_of(all)
      (
        v2(fmax(lo.x, from.x), fmax(lo.y, from.y)),
        v2(fmin(hi.x, to.x), fmin(hi.y, to.y)),
      )
    }
  }
  if !(lo.x <= hi.x && lo.y <= hi.y) {
    return []
  }
  let in_any = (
    rs : Array[(Array[@values.Vec2], Array[Array[@values.Vec2]])],
    c : @values.Vec2,
  ) => rs.any(r => ring_holds(r.0, c) && !r.1.any(h => ring_holds(h, c)))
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
      if in_any(outer, c) &&
        within.map_or(true, rs => in_any(rs, c)) &&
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
/// The pieces a cut parted from the panels, in the flat.
fn Sheet::loose_pieces(
  self : Sheet,
  flat : Flat,
) -> Array[(Piece, @values.Region2)] raise SheetError {
  let out = []
  for l in self.loose {
    out.push((Piece::OfPanel(l.0), carried(at(flat.places, l.0), l.1)))
  }
  out
}

///|
/// The fields over `pieces` and the loose ones, each with its holes' centres in the flat as it is
/// laid out.
fn Sheet::fields(
  self : Sheet,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
) -> Array[(Perforation, Array[@values.Vec2])] raise SheetError {
  let turn = self.reader(flat)
  let all = [..pieces, ..self.loose_pieces(flat)]
  let regions = union_all(all.map(p => p.1)).map(turn)
  let place = self.flat_frame(flat.places).inverse()
  let out = []
  for p in self.perforations {
    let zones = flat.zones
      .filter(z => z.joint < p.joints)
      .map(z => turn(z.region))
    let centres = grid(p, regions, zones).map(c => place.point(v2(c.x, -c.y)))
    out.push((p, centres))
  }
  out
}

///|
/// The flat panel's piece a hole goes through, clear of every bend.
fn bore_through(
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  c : @values.Vec2,
  r : Double,
) -> Int32? {
  if flat.zones.any(z => away_from(z.region, c) < r) {
    return None
  }
  pieces.search_by(p => p.0 is OfPanel(_) && p.1.holds(c))
}

///|
/// The holes that go into the body of the settled sheet. Refused: two fields' that meet, and one
/// that meets a bead.
fn Sheet::bores(
  self : Sheet,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
) -> Array[Bore] raise SheetError {
  let out : Array[Bore] = []
  if !self.perforations.any(p => p.model && !p.held) {
    return out
  }
  let beads = self.beads.map(b => {
    let place = at(flat.places, b.panel)
    let foot = b.plan(self.rule.thickness).footprint(b)
    (
      {
        outer: ({ segs: foot.map(s => carried_seg(place, s)), } : @values.Loop2).ccw(),
        holes: [],
      } : @values.Region2)
  })
  let mut widest = 0.0
  for x in self.fields(flat, pieces) {
    let (p, centres) = x
    if !p.model || p.held {
      continue
    }
    let radius = p.diameter / 2.0
    widest = fmax(widest, radius)
    for centre in centres {
      guard bore_through(flat, pieces, centre, radius) is Some(piece) else {
        continue
      }
      if beads.any(b => away_from(b, centre) <= radius + TOUCH) {
        raise Refused(
          "the perforation \{p.feature} is cut into the solid and a hole of it meets a bead: keep the field off the bead",
        )
      }
      out.push({ piece, centre, radius, feature: p.feature, })
    }
  }
  guard out.length() <= MOST_BORES else {
    raise Refused(
      "the perforations cut into the solid put \{out.length()} holes in it, more than one solid takes (\{MOST_BORES}): cut fewer into the solid, or leave a field in the flat pattern only (cut: annotate)",
    )
  }
  // Each hole against those of other fields in its own square of the flat and the ones beside it.
  let wide = 2.0 * widest + TOUCH
  let square = (c : @values.Vec2) => {
    ((c.x / wide).floor().to_int64(), (c.y / wide).floor().to_int64())
  }
  let squares : Map[(Int64, Int64), Array[Bore]] = Map([])
  for b in out {
    let (i, j) = square(b.centre)
    for x in (i - 1)..<=(i + 1) {
      for y in (j - 1)..<=(j + 1) {
        for o in squares.get((x, y)).unwrap_or([]) {
          if o.feature != b.feature &&
            o.centre.dist2(b.centre) <= o.radius + b.radius + TOUCH {
            raise Refused(
              "the perforations \{o.feature} and \{b.feature} are both cut into the solid and their holes meet: keep their fields apart",
            )
          }
        }
      }
    }
    match squares.get((i, j)) {
      Some(all) => all.push(b)
      None => squares[(i, j)] = [b]
    }
  }
  out
}

///|
/// What the sheet's perforations take from the measure of its body, as it lies now, but the holes
/// the body has.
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
  // a cylinder across the sheet, about the point `q` of the plane at `place`
  let straight = (place : @geom.Rigid3, q : @values.Vec2, r : Double) => {
    let v = PI * r * r * t
    sum.count += 1
    sum.volume += v
    sum.area += 2.0 * PI * r * t - 2.0 * PI * r * r
    sum.moment = sum.moment + place.point(v3(q.x, q.y, t / 2.0)).scale(v)
  }
  let everywhere = [..pieces, ..settled.loose_pieces(flat)]
  for x in settled.fields(flat, pieces) {
    let (p, centres) = x
    let r = p.diameter / 2.0
    for c in centres {
      // The body has this one.
      if p.model && !p.held && bore_through(flat, pieces, c, r) is Some(_) {
        continue
      }
      if self.unfolded {
        straight(
          settled.laid_place(),
          settled.flat_frame(flat.places).point(c),
          r,
        )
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
      for q in everywhere {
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
        (Some(i), _) =>
          straight(at(places, i), at(flat.places, i).inverse().point(c), r)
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
