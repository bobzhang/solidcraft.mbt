// What a cut of the sheet's body takes from the sheet, folded or unfolded, so that later sheet
// metal features know it. Ported from crates/doc/src/sheet_surface_cuts.rs (`onto_panels`,
// `left`, `largest`, `spans_joint`, `holder`, `weighed`) and `take_cuts_into_panel_at`,
// `edge_left_by_cuts` and `give_back_cuts` of crates/doc/src/sheet_surface_features.rs. The
// original reads the cut off the two bodies' faces; here the tool's own prism says what it took,
// and the body's volume after the cut has to agree.

///|
/// A tool square to a plane: profiles on it, from `from` to `to` along its normal, with the names
/// of the walls their curves leave (`F5:side:c1`, empty for none), each outline's first and then each hole's.
pub(all) struct Prism {
  plane : @values.Plane
  regions : Array[@values.Region2]
  from : Double
  to : Double
  walls : Array[Array[String]]
}

///|
/// How wide a piece the planar booleans leave must be to be one.
const SLIVER : Double = 1.0e-8

///|
fn width_of(r : @values.Region2) -> Double {
  let around = edges_of(r).fold(init=0.0, (s, e) => s + e.length())
  if around > 0.0 {
    2.0 * r.area() / around
  } else {
    0.0
  }
}

///|
fn area_of(rs : Array[@values.Region2]) -> Double {
  rs.fold(init=0.0, (s, r) => s + r.area())
}

///|
fn minus(
  a : Array[@values.Region2],
  b : Array[@values.Region2],
) -> Array[@values.Region2] raise SheetError {
  let mut out = a
  for r in b {
    out = combine(out, [r], false)
  }
  out.filter(r => width_of(r) > SLIVER)
}

///|
fn common(
  a : @values.Region2,
  b : @values.Region2,
) -> Array[@values.Region2] raise SheetError {
  minus([a], minus([a], [b]))
}

///|
fn off_seg(s : @values.Seg2, p : @values.Vec2) -> Double {
  s.point_at(fmax(0.0, fmin(1.0, s.closest_param(p)))).dist2(p)
}

///|
/// How far `p` lies from a region: 0 inside.
fn away_from(r : @values.Region2, p : @values.Vec2) -> Double {
  if r.holds(p) {
    return 0.0
  }
  let mut best = @double.infinity
  for s in edges_of(r) {
    best = fmin(best, off_seg(s, p))
  }
  best
}

///|
/// A point inside a region: the middle of the longest stretch of the line across its box's middle.
fn inside_point(r : @values.Region2) -> @values.Vec2 raise SheetError {
  let (lo, hi) = box_of(
    edges_of(r).fold(init=[], (all, s) => {
      let b = seg_box(s)
      all + [b.0, b.1]
    }),
  )
  let mut best = lo.lerp2(hi, 0.5)
  let mut most = 0.0
  for f in [0.5, 0.381966, 0.7236] {
    let y = lo.y + (hi.y - lo.y) * f
    let line : @values.Seg2 = Line(a=v2(lo.x - 1.0, y), b=v2(hi.x + 1.0, y))
    let xs = []
    for s in edges_of(r) {
      for p in meetings(line, s) {
        xs.push(p.x)
      }
    }
    xs.sort()
    for i in 1..<xs.length() {
      let m = v2((xs[i - 1] + xs[i]) / 2.0, y)
      if xs[i] - xs[i - 1] > most && r.holds(m) {
        most = xs[i] - xs[i - 1]
        best = m
      }
    }
    if most > 0.0 {
      break
    }
  }
  best
}

///|
/// The panel a cut's region is kept with: the one it lies in, else nearest.
fn holder(
  pieces : Array[(Piece, @values.Region2)],
  r : @values.Region2,
) -> Int32 raise SheetError {
  let x = inside_point(r)
  let mut best : (Double, Int32)? = None
  for p in pieces {
    let i = match p.0 {
      OfPanel(i) | TabOf(panel=i, ..) => i
      OfZone(_) => continue
    }
    let d = away_from(p.1, x)
    if best is None || (best is Some((b, _)) && d < b) {
      best = Some((d, i))
    }
  }
  match best {
    Some((_, i)) => i
    None =>
      raise NotCovered("a cut that leaves no panel of the sheet any material")
  }
}

///|
/// The points where a panel's joints hold it.
fn Sheet::holders(self : Sheet, i : Int32) -> Array[@values.Vec2] {
  let out = []
  for j in self.joints {
    let (a, b) = match j.kind {
      Bent(b) => ((b.near.0 + b.near.1) / 2.0, (b.far.0 + b.far.1) / 2.0)
      RunsOn(l, _) => (l / 2.0, l / 2.0)
      Ripped(_) => (0.0, 0.0)
    }
    if j.a.panel == i {
      out.push(j.a.point(a))
    }
    if j.b.panel == i {
      out.push(j.b.point(b))
    }
  }
  out
}

///|
/// The largest of the pieces; of pieces as large, the one farthest left, then lowest.
fn largest(
  pieces : Array[@values.Region2],
  tol : Double,
) -> Int32 raise SheetError {
  let areas = pieces.map(r => r.area())
  let corners = pieces.map(r => {
    box_of(
      r.outer.segs.fold(init=[], (all, s) => {
        let b = seg_box(s)
        all + [b.0, b.1]
      }),
    ).0
  })
  let top = areas.fold(init=0.0, fmax)
  let mut left = []
  for i, a in areas {
    if top - a <= 1.0e-9 * top {
      left.push(i)
    }
  }
  for axis in [(c : @values.Vec2) => c.x, (c : @values.Vec2) => c.y] {
    let mut low = @double.infinity
    for i in left {
      low = fmin(low, axis(at(corners, i)))
    }
    let kept = []
    for i in left {
      if axis(at(corners, i)) - low <= tol {
        kept.push(i)
      }
    }
    left = kept
  }
  at(left, 0)
}

///|
/// Panel `i` without `gone`: the piece that holds its joints stays the panel, the others are loose.
fn Sheet::take(
  self : Sheet,
  i : Int32,
  gone : @values.Region2,
) -> Unit raise SheetError {
  let region = at(self.panels, i).region
  let left = minus([region], [gone])
  guard !left.is_empty() else {
    raise NotCovered("a cut that leaves nothing of a panel")
  }
  let held = []
  for p in self.holders(i) {
    let mut best = (@double.infinity, 0)
    for k, r in left {
      let d = away_from(r, p)
      if d < best.0 {
        best = (d, k)
      }
    }
    if !held.contains(best.1) {
      held.push(best.1)
    }
  }
  let keep = match held {
    [] => largest(left, 1.0e-7)
    [k] => k
    _ =>
      raise NotCovered(
        "a cut that parts a panel into pieces that each hold a joint",
      )
  }
  for k, r in left {
    if k == keep {
      self.set_region(i, joined_up(r))
    } else {
      // it stays as the cut left it, a wall for each of its edges
      self.loose.push((i, r))
    }
  }
}

///|
fn measure_of(b : @brep.Brep) -> (Double, Double) raise SheetError {
  let m = @tess.measure(b) catch {
    e => raise NotCovered("measuring a body: \{e}")
  }
  (m.volume, m.area)
}

///|
fn volume_of(b : @brep.Brep) -> Double raise SheetError {
  measure_of(b).0
}

///|
/// Marks where a cut left material past a bend's end with nothing of the panel beyond the bend's
/// band: the panel keeps it, where the flat would trim it as a corner the bend parts from the
/// panel. An overhang trimmed before the cut stays trimmed (`keep_overhangs`).
fn Sheet::keep_overhangs(self : Sheet, before : Flat) -> Unit raise SheetError {
  for o in self.settle().0.flat().overhangs {
    if before.overhangs.contains(o) {
      continue
    }
    guard self.bend(o.0) is Some((joint, bend)) else { continue }
    put(self.joints, o.0, {
      ..joint,
      kind: Bent({ ..bend, keeps: [..bend.keeps, (o.1, o.2)], }),
    })
  }
}

///|
/// The sheet with what `tools` cut from its body, and the body built again. `now` is that body as
/// the cuts left it: where the sheet, less what the tools take from its flat panels (or, unfolded,
/// from its flat), doesn't have its volume and area, the sheet can't hold the cut. `drawn`: the
/// plane and the outlines the tools were drawn with. `drilled`: they are round holes, each a circle
/// of the panel's chart where it is clear of all else.
pub fn Sheet::cut(
  self : Sheet,
  tools : Array[Prism],
  now : @brep.Brep,
  feature~ : String,
  slack~ : Double = 0.0,
  drawn? : (@values.Plane, Array[@values.Region2]),
  drilled~ : Bool = false,
) -> Made raise SheetError {
  let sheet = self.copy()
  let (settled, _) = self.settle()
  let flat = settled.flat()
  let pieces = flat.pieces()
  for tool in self.in_place_order(tools) {
    self.take_prism(sheet, tool, flat, pieces, drawn, drilled)
  }
  sheet.keep_overhangs(flat)
  let made = sheet.built(feature, [])
  guard weighs_like(made.body, now, slack) else {
    raise NotCovered(
      "a cut the sheet's flat panels don't show: it reaches a bend or a seam",
    )
  }
  made
}

///|
/// One step's tools as the original's kernel orders what they leave (`canonical`): panel by panel,
/// in each by the smallest corner of the outline, by x and then y of the panel's chart.
fn Sheet::in_place_order(self : Sheet, tools : Array[Prism]) -> Array[Prism] {
  if tools.length() < 2 {
    return tools
  }
  let charts = self.charts() catch { _ => return tools }
  let cell = (x : Double) => (x / 1.0e-7).round()
  let keys = []
  for k, tool in tools {
    let place = (p : @values.Vec2) => {
      tool.plane.origin + tool.plane.x.scale(p.x) + tool.plane.y.scale(p.y)
    }
    let mut key = None
    for i, chart in charts {
      if key is Some(_) || chart.z.cross(tool.plane.normal()).len() > 1.0e-9 {
        continue
      }
      let back = chart.inverse()
      for r in tool.regions {
        for s in halved(r.outer.segs) {
          let q = back.point(place(s.start()))
          if key is None && !self.panels[i].region.holds(v2(q.x, q.y)) {
            continue
          }
          let here = (i, cell(q.x), cell(q.y), k)
          if key is None || (key is Some(least) && here < least) {
            key = Some(here)
          }
        }
      }
    }
    guard key is Some(key) else { return tools }
    keys.push(key)
  }
  keys.sort()
  keys.map(key => tools[key.3])
}

///|
/// The edges of what was `drawn`, where `onto` takes the points of its plane.
fn drawn_in(
  drawn : (@values.Plane, Array[@values.Region2])?,
  onto : (@values.Vec3) -> @values.Vec2,
) -> Array[@values.Seg2] {
  guard drawn is Some((plane, regions)) else { return [] }
  let f = (p : @values.Vec2) => {
    onto(plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y))
  }
  let o = f(v2(0.0, 0.0))
  let x = f(v2(1.0, 0.0)) - o
  let over = x.cross2(f(v2(0.0, 1.0)) - o) < 0.0
  let turn = @det.atan2(x.y, x.x)
  let out = []
  for r in regions {
    for l in r.loops() {
      for s in l.segs {
        out.push(charted_seg(s, f, turn, over))
      }
    }
  }
  out
}

///|
/// The one of `lines` that `s` lies along, in a sheet of thickness `t`.
fn drawn_along(
  lines : Array[@values.Seg2],
  s : @values.Seg2,
  t : Double,
) -> @values.Seg2? {
  let small = fmax(t * 1.0e-3, 1.0e-6)
  let run = [s.start(), s.point_at(0.5), s.end()]
  lines.iter().find_first(l => run.all(p => on_edge(l, p, small)))
}

///|
/// `hole`, a circle clear of everything in this region, as the original draws a drill's: from the
/// x axis round.
fn @values.Region2::clear_circle(
  self : @values.Region2,
  hole : @values.Region2,
) -> @values.Loop2? {
  guard hole
    is { outer: { segs: [Arc(center~, radius~, sweep~, ..)], }, holes: [], } &&
    (sweep.abs() - TAU).abs() <= 1.0e-9 &&
    self.holds(center) &&
    self.loops().all(l => l.segs.all(s => off_seg(s, center) > radius + 2.0e-4)) else {
    return None
  }
  Some(@values.Loop2::circle(center, radius))
}

///|
/// `r`, which is to be taken out of a panel, so that what is left has each outline of it start at
/// its smallest corner, by x and then y, as one read off a body does (`canonical` of
/// solidcore-kernel/src/prism/sheet.rs): run back, the edge that ends there comes first. A
/// circle whose wall has no name (`halves`) has a corner on either side, as on the body it was read
/// off.
fn from_smallest(r : @values.Region2, halves~ : Bool) -> @values.Region2 {
  let cell = (x : Double) => (x / 1.0e-7).round()
  let less = (a : @values.Vec2, b : @values.Vec2) => {
    let (ax, bx) = (cell(a.x), cell(b.x))
    ax < bx || (ax == bx && cell(a.y) < cell(b.y))
  }
  let turned = (l : @values.Loop2) => {
    let segs = if halves { halved(l.segs) } else { l.segs }
    let mut first = 0
    for i, s in segs {
      if less(s.end(), segs[first].end()) {
        first = i
      }
    }
    let n = segs.length()
    ({ segs: Array::makei(n, i => segs[(first + i) % n]), } : @values.Loop2)
  }
  { outer: turned(r.outer), holes: r.holes.map(turned), }
}

///|
fn nameless(walls : Array[String]?) -> Bool {
  walls.unwrap_or([]).all(name => name == "")
}

///|
/// Notes the wall of a drill's circle `c` in panel `i`.
fn Sheet::drill(
  self : Sheet,
  i : Int32,
  c : @values.Loop2,
  names : Array[String]?,
  folded : Bool,
) -> Unit {
  let segs = []
  if names is Some([name, ..]) && name != "" {
    for s in c.segs {
      segs.push((s, name, Some(s)))
    }
  }
  self.holes.push({ panel: i, segs, folded, })
}

///|
/// Takes one tool's prism from `sheet`, a copy of this one that earlier tools may have cut.
fn Sheet::take_prism(
  self : Sheet,
  sheet : Sheet,
  tool : Prism,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  drawn : (@values.Plane, Array[@values.Region2])?,
  drilled : Bool,
) -> Unit raise SheetError {
  let t = self.rule.thickness
  let normal = tool.plane.normal()
  let (lo, hi) = (fmin(tool.from, tool.to), fmax(tool.from, tool.to))
  // the tool in a chart, or none where it stops short of it
  let onto = (place : @geom.Rigid3) => {
    if place.z.cross(normal).len() > 1.0e-9 {
      return None
    }
    let a = (place.shift - tool.plane.origin).dot(normal)
    let b = a + place.z.dot(normal) * t
    let (z0, z1) = (fmin(a, b), fmax(a, b))
    if hi <= z0 + 1.0e-9 || lo >= z1 - 1.0e-9 {
      return None
    }
    let back = place.inverse()
    let world = (p : @values.Vec2) => {
      let q = back.point(
        tool.plane.origin + tool.plane.x.scale(p.x) + tool.plane.y.scale(p.y),
      )
      v2(q.x, q.y)
    }
    Some((world, lo <= z0 + 1.0e-7 && hi >= z1 - 1.0e-7))
  }
  let carry = (r : @values.Region2, f : (@values.Vec2) -> @values.Vec2) => {
    let o = f(v2(0.0, 0.0))
    let x = f(v2(1.0, 0.0)) - o
    let turned = x.cross2(f(v2(0.0, 1.0)) - o) < 0.0
    let angle = @det.atan2(x.y, x.x)
    let seg = (s : @values.Seg2) => charted_seg(s, f, angle, turned)
    let outer = ({ segs: r.outer.segs.map(seg), } : @values.Loop2)
    let holes = r.holes.map(h => ({ segs: h.segs.map(seg), } : @values.Loop2))
    (
      (
        { outer: outer.ccw(), holes: holes.map(h => h.ccw().run_back()), } :
        @values.Region2),
      seg,
    )
  }
  for k, r in tool.regions {
    let named = (
      seg : (@values.Seg2) -> @values.Seg2,
      lines : Array[@values.Seg2],
    ) => {
      let out = []
      let mut i = 0
      for l in [r.outer, ..r.holes] {
        for s in l.segs {
          if tool.walls.get(k) is Some(names) &&
            names.get(i) is Some(n) &&
            n != "" {
            let s = seg(s)
            out.push((s, n, drawn_along(lines, s, t)))
          }
          i += 1
        }
      }
      out
    }
    if self.unfolded {
      guard onto(self.laid_place()) is Some((g, through)) else { continue }
      let laid = self.flat_frame(flat.places).inverse()
      let f = (p : @values.Vec2) => laid.point(g(p))
      guard through else { raise NotCovered("a pocket in a sheet") }
      let (region, seg) = carry(r, f)
      // what it takes, as the flat's pieces have it
      let met = []
      let mut across = false
      for p in pieces {
        let c = common(p.1, region)
        if !c.is_empty() {
          met.push((p.0, c))
          if !(p.0 is OfPanel(_)) || !(p.0 == met[0].0) {
            across = true
          }
        }
      }
      if met.is_empty() {
        continue
      }
      let panel = if across {
        let all = met.fold(init=[], (all, m) => all + m.1)
        let gone = union_all(all)
        for g in gone {
          let panel = holder(pieces, g)
          sheet.cuts.push({
            panel,
            region: carried(at(flat.places, panel).inverse(), g),
          })
        }
        0
      } else {
        guard met[0].0 is OfPanel(i) else { raise Broken("a cut nowhere") }
        let region = carried(at(flat.places, i).inverse(), region)
        if drilled && at(sheet.panels, i).region.clear_circle(region) is Some(c) {
          sheet.take(i, { outer: c, holes: [], })
          sheet.drill(i, c, tool.walls.get(k), false)
          continue
        }
        sheet.take(
          i,
          if drawn is None {
            from_smallest(region, halves=nameless(tool.walls.get(k)))
          } else {
            region
          },
        )
        i
      }
      let back = at(flat.places, panel).inverse()
      let place = self.laid_place().inverse()
      sheet.holes.push({
        panel,
        segs: named(
          s => carried_seg(back, seg(s)),
          drawn_in(drawn, p => {
            let q = place.point(p)
            back.point(laid.point(v2(q.x, q.y)))
          }),
        ),
        folded: false,
      })
      continue
    }
    let places = self.places()
    for i, place in places {
      if at(self.panels, i).wound is Some(_) {
        continue
      }
      guard onto(place) is Some((f, through)) else { continue }
      let (region, seg) = carry(r, f)
      if common(at(sheet.panels, i).region, region).is_empty() {
        continue
      }
      guard through else { raise NotCovered("a pocket in a sheet") }
      if drilled && at(sheet.panels, i).region.clear_circle(region) is Some(c) {
        sheet.take(i, { outer: c, holes: [], })
        sheet.drill(i, c, tool.walls.get(k), true)
        continue
      }
      sheet.take(
        i,
        if drawn is None {
          from_smallest(region, halves=nameless(tool.walls.get(k)))
        } else {
          region
        },
      )
      let back = place.inverse()
      let lines = drawn_in(drawn, p => {
        let q = back.point(p)
        v2(q.x, q.y)
      })
      sheet.holes.push({ panel: i, segs: named(seg, lines), folded: true, })
    }
  }
}

///|
/// The sheet's body, built again as it was last.
pub fn Sheet::body(self : Sheet, feature~ : String) -> Made raise SheetError {
  self.built(feature, [])
}

///|
/// The sheet laid flat. `fixed`: a point on the flat panel that stays where it is, one the sheet
/// was made with: a flange or a hem has no place of its own (`flat_at`).
pub fn Sheet::unfold(
  self : Sheet,
  fixed? : @values.Vec3,
  feature~ : String,
) -> Made raise SheetError {
  guard !self.unfolded else { raise Refused("no sheet metal body to unfold") }
  let mut laid = self.laid
  let mut flat_place = self.flat_place
  if fixed is Some(p) {
    let near = 1.0e-4 * (1.0 + p.len())
    let mut found : Int32? = None
    for i, place in self.places() {
      let q = place.inverse().point(p)
      if found is None &&
        q.z >= -near &&
        q.z <= self.rule.thickness + near &&
        at(self.panels, i).placed &&
        at(self.panels, i).wound is None &&
        at(self.panels, i).region.holds(v2(q.x, q.y)) {
        found = Some(i)
      }
    }
    guard found is Some(i) else {
      raise Refused("the fixed point lies on no flat panel of the sheet")
    }
    laid = i
    flat_place = None
  }
  let flat = { ..self, unfolded: true, crossed: false, laid, flat_place, }
  let notes = []
  // (a converted body's largest wall stays; any other sheet knows which since it was made)
  if fixed is None &&
    flat_place is None &&
    self.laid_by_size &&
    flat.nearly_as_large() {
    notes.push(ALIKE_WALLS)
  }
  if flat.has_nearly_equal_pieces() {
    notes.push(ALIKE_PIECES)
  }
  if at(self.panels, laid).wound is Some({ other: Some(other), form, .. }) &&
    flat_place is Some(place) {
    let far = decimals(other.abs(), 1)
    let same = "SolidCraft may lay the same shape a full turn of the roll away"
    notes.push(
      match form {
        Drum(_, _) =>
          "\{same}, \{far} mm toward \{toward(place.vector(v3(0.0, other, 0.0)))}"
        Cone(_) => {
          let up = toward(place.z)
          let way = if other > 0.0 { "counterclockwise" } else { "clockwise" }
          let opposite = if other > 0.0 {
            "clockwise"
          } else {
            "counterclockwise"
          }
          let (way, up) = if up is ['-', .. rest] {
            (opposite, "+" + rest.to_owned())
          } else {
            (way, up)
          }
          "\{same}, turned \{far}° \{way} about the cone's apex, seen from \{up}"
        }
      },
    )
  }
  flat.built(feature, notes)
}

///|
/// The axis a direction runs along most closely, with its sign.
fn toward(v : @values.Vec3) -> String {
  let (x, y, z) = (v.x.abs(), v.y.abs(), v.z.abs())
  let (along, name) = if x >= y && x >= z {
    (v.x, "X")
  } else if y >= z {
    (v.y, "Y")
  } else {
    (v.z, "Z")
  }
  (if along < 0.0 { "-" } else { "+" }) + name
}

///|
/// What a sheet laid flat says where rounding decides which of its walls stays in place.
const ALIKE_WALLS : String = "two walls are the same size to within rounding: which of them stays in place can differ from SolidCraft; choose one with a fixed point"

///|
/// What a sheet laid flat says where rounding decides which of its loose pieces lies first.
const ALIKE_PIECES : String = "two loose pieces are the same size to within rounding: which of them lies first can differ from SolidCraft"

///|
/// Whether two areas are the same but for rounding.
fn nearly_equal(a : Double, b : Double) -> Bool {
  a != b && (a - b).abs() <= 1.0e-9 * a
}

///|
/// Whether another panel is as large as the one the flat is laid out from but for rounding.
fn Sheet::nearly_as_large(self : Sheet) -> Bool raise SheetError {
  let most = at(self.panels, self.laid).region.area()
  self.panels.iter().any(p => nearly_equal(most, p.region.area()))
}

///|
/// Whether the largest panels of two pieces laid beside the one that stays are as large as each
/// other but for rounding.
fn Sheet::has_nearly_equal_pieces(self : Sheet) -> Bool raise SheetError {
  let piece = self.pieces_of()
  let most : Map[Int32, Double] = Map([])
  for first in piece {
    if first != at(piece, self.laid) && !most.contains(first) {
      most[first] = self.largest_of(piece, first)
    }
  }
  let areas = most.values().to_array()
  areas.iter().any(a => areas.iter().any(b => nearly_equal(a, b)))
}

///|
pub fn Sheet::refold(self : Sheet, feature~ : String) -> Made raise SheetError {
  guard self.unfolded else { raise Broken("a sheet that is not unfolded") }
  { ..self, unfolded: false, crossed: false, }.built(feature, [])
}

///|
/// The sheet's cuts across bends in panel `i`'s chart.
fn Sheet::cuts_on(
  self : Sheet,
  places : Array[@geom.Rigid2],
  i : Int32,
) -> Array[@values.Region2] raise SheetError {
  let back = at(places, i).inverse()
  let out = []
  for c in self.cuts {
    out.push(carried(back, carried(at(places, c.panel), c.region)))
  }
  out
}

///|
/// Where the free edge nearest `p` is one the cuts across bends leave inside a panel, that panel
/// takes the cuts into its outline. The sheet builds the same.
fn Sheet::take_cuts_at(
  self : Sheet,
  p : @values.Vec3,
) -> Int32? raise SheetError {
  if self.cuts.is_empty() {
    return None
  }
  let quiet = (s : Sheet) => s.free_edge_at(p) catch { _ => None }
  let found = quiet(self)
  let t = self.rule.thickness
  let flats = self.flat_places()
  for i, place in self.places() {
    let q = place.inverse().point(p)
    if !(q.z >= -t - 1.0e-6 && q.z <= 2.0 * t + 1.0e-6) {
      continue
    }
    let region = at(self.panels, i).region
    let left = minus([region], self.cuts_on(flats, i))
    guard left.length() == 1 &&
      region.area() - left[0].area() > 1.0e-9 * fmax(region.area(), 1.0) else {
      continue
    }
    let taken = self.copy()
    taken.set_region(i, left[0])
    guard quiet(taken) is Some(e) && e.panel == i else { continue }
    let along = found is Some(f) &&
      f.panel == i &&
      from_stretch(e.a, f.a, f.b) <= 1.0e-6 &&
      from_stretch(e.b, f.a, f.b) <= 1.0e-6
    if !along {
      self.set_region(i, left[0])
      return Some(i)
    }
  }
  None
}

///|
/// The stretch of an edge the cuts across bends leave, the one nearest the pick.
fn Sheet::edge_left(
  self : Sheet,
  e : FreeEdge,
  pick : @values.Vec3,
) -> FreeEdge raise SheetError {
  if self.cuts.is_empty() {
    return e
  }
  let d = way2(e.a, e.b)
  let len = e.a.dist2(e.b)
  let cuts = self.cuts_on(self.flat_places(), e.panel)
  let inset = d.left().scale(fmax(len * 1.0e-7, 1.0e-9))
  let from = e.a + inset
  let line : @values.Seg2 = Line(a=from, b=e.b + inset)
  let breaks = [0.0, len]
  for r in cuts {
    for s in edges_of(r) {
      for p in meetings(line, s) {
        let x = (p - from).dot2(d)
        if x >= 0.0 && x <= len {
          breaks.push(x)
        }
      }
    }
  }
  breaks.sort()
  let left : Array[(Double, Double)] = []
  for i in 1..<breaks.length() {
    let (lo, hi) = (breaks[i - 1], breaks[i])
    if hi - lo <= len * 1.0e-9 {
      continue
    }
    let m = from + d.scale((lo + hi) / 2.0)
    if cuts.any(r => r.holds(m)) {
      continue
    }
    match left.last() {
      Some(l) if l.1 >= lo => left[left.length() - 1] = (l.0, hi)
      _ => left.push((lo, hi))
    }
  }
  let q = at(self.places(), e.panel).inverse().point(pick)
  let along = (v2(q.x, q.y) - e.a).dot2(d)
  let mut best : (Double, (Double, Double))? = None
  for s in left {
    let off = fmax(fmax(s.0 - along, along - s.1), 0.0)
    if best is None || (best is Some((b, _)) && off < b) {
      best = Some((off, s))
    }
  }
  guard best is Some((_, (lo, hi))) else {
    raise Refused(
      "a cut has taken that edge away; pick an edge the sheet still has",
    )
  }
  if lo <= 0.0 && hi >= len {
    e
  } else {
    { ..e, a: e.a + d.scale(lo), b: e.a + d.scale(hi), }
  }
}

///|
/// Gives flanges made on the edges cuts left (`took`, the panels that took those cuts in) the
/// flat those cuts took: `give_back_cuts`.
fn Sheet::give_back_cuts(
  self : Sheet,
  before : Sheet,
  took : Array[Int32],
) -> Unit raise SheetError {
  if self.cuts.is_empty() || took.is_empty() {
    return
  }
  let (n0, j0) = (before.panels.length(), before.joints.length())
  let flat = self.settle().0.flat()
  let old = before.settle().0.flat()
  let moved = (i : Int32, r : @values.Region2) => {
    carried(at(flat.places, i), carried(at(old.places, i).inverse(), r))
  }
  let cover = []
  for i in n0..<self.panels.length() {
    cover.push(at(flat.panels, i))
  }
  for z in flat.zones {
    if z.joint >= j0 {
      cover.push(z.region)
    }
  }
  for i in took {
    cover.append(minus([at(flat.panels, i)], [moved(i, at(old.panels, i))]))
  }
  let cover = union_all(cover.filter(r => width_of(r) > SLIVER))
  if cover.is_empty() {
    return
  }
  let there = []
  for i in 0..<n0 {
    if !took.contains(i) {
      there.push(moved(i, at(old.panels, i)))
    }
  }
  for z in old.zones {
    there.push(moved(z.panels.0, z.region))
  }
  let cuts = []
  for c in self.cuts {
    let r = carried(at(flat.places, c.panel), c.region)
    let back = []
    for g in cover {
      back.append(common(r, g))
    }
    if area_of(back) <= 1.0e-6 {
      cuts.push(c)
      continue
    }
    for b in back {
      for x in there {
        guard area_of(common(b, x)) <= 1.0e-6 else {
          raise Refused(
            "not supported yet: the flange lies flat where the cut across the bend took material of another panel or bend; make the flange lower",
          )
        }
      }
    }
    let onto = at(flat.places, c.panel).inverse()
    for r in minus([r], cover) {
      cuts.push({ panel: c.panel, region: carried(onto, r), })
    }
  }
  self.cuts.clear()
  self.cuts.append(cuts)
}
