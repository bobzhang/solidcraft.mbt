// Plug and slot welds: a hole of one part filled down to the part under it, flush, convex or
// concave. Ported from `crates/feature-weld/src/weld_plug.rs`.

///|
/// How far below a hole the part under a plug weld may lie, and where that is said.
const PLUG_GAP = 2.0

///|
const PLUG_GAP_SOURCE = "AWS D1.1:2000 5.22.1.1, faying surfaces of plug and slot welds"

///|
/// How high a crown is that the weld gives no size for.
const PLUG_CROWN = 1.0

///|
/// How far from square a face may lean and still be square to a weld.
const SQUARE = 1.0e-7

///|
/// The weld's face: how high its middle stands over the flush one, below 0 for a dish.
priv struct PlugFace {
  rise : Double
}

///|
/// A closed hole of the top part, over one part below.
priv struct Hole {
  /// The hole's own faces: its walls and steps.
  faces : Array[Int32]
  /// The part's faces it opens onto, and the hole's loops there.
  top : Int32
  top_loops : Array[Int32]
  bottom : Int32
  bottom_loop : Int32
  thickness : Double
  /// The way out of the part below, and a point of the rim on the bottom face.
  up : Vec3
  at : Vec3
  /// The part below stands in the hole, a tab in its slot, and not under it.
  standing : Bool
}

///|
priv enum Filled {
  Fill(body~ : Part, gap~ : Double?)
  /// The part below doesn't reach under the whole hole, in words.
  Short(String)
}

///|
/// How high over `at` a flat face square to `up` lies.
fn Part::square_level(
  self : Part,
  face : Int32,
  up : Vec3,
  at : Vec3,
) -> Double? raise Refusal {
  if !self.flat(face) {
    return None
  }
  guard self.edges().iter().find_first(e => e.0.contains(face)) is Some(edge) &&
    edge.1 is [p, ..] else {
    return None
  }
  if length(cross(self.normal(face, p), up)) > SQUARE {
    return None
  }
  Some(dot(p - at, up))
}

///|
/// The edges of one loop of a face.
fn Part::loop_edges(self : Part, face : Int32, which : Int32) -> Array[Int32] {
  match self.brep.faces[face].loops[which] {
    Edges(edges~) => edges.map(e => e.edge)
    Vertex(_) => []
  }
}

///|
/// The faces on the other side of these edges.
fn Part::across_edges(
  self : Part,
  edges : Array[Int32],
  not : Int32,
) -> Array[Int32] raise Refusal {
  let out = []
  for e in edges {
    for f in self.edges()[e].0 {
      if f != not && !out.contains(f) {
        out.push(f)
      }
    }
  }
  out.sort()
  out
}

///|
/// Where a line down from `at` meets the part, one that starts on it included.
fn Part::hits_below(
  self : Part,
  at : Vec3,
  up : Vec3,
) -> Array[@boolean.Hit] raise Refusal {
  self
  .hits(at + up.scale(ZONE), -up)
  .map(h => { ..h, distance: (h.distance - ZONE).max(0.0), })
}

///|
/// The faces reached from some without crossing a stop, and the stops met.
fn Part::reached(
  self : Part,
  from : Array[Int32],
  bottom : Int32,
  stops : Array[Bool],
  region : Array[Int32],
  met : Array[Int32],
) -> Unit raise Refusal {
  let stack = from.copy()
  while stack.pop() is Some(f) {
    if f == bottom || region.contains(f) || met.contains(f) {
      continue
    }
    if stops[f] {
      met.push(f)
      continue
    }
    region.push(f)
    for k in 0..<self.brep.faces[f].loops.length() {
      stack.append(self.across_edges(self.loop_edges(f, k), f))
    }
  }
}

///|
/// The holes of `top` over `below`: the one the face `picked` belongs to, or all that are closed
/// all round and have a flat top.
fn holes_over(
  top : Part,
  below : Part,
  picked : Int32?,
) -> Array[Hole] raise Refusal {
  let found = []
  let count = top.brep.faces.length()
  for bottom in 0..<count {
    let loops = top.brep.faces[bottom].loops.length()
    if loops < 2 || !top.flat(bottom) {
      continue
    }
    let outer = top.outline(bottom)
    guard top.loop_edges(bottom, outer) is [first, ..] else { continue }
    let up = -top.normal(bottom, top.edge_middle(first))
    let mut stops : Array[Bool]? = None
    for which in 0..<loops {
      let rim = top.loop_edges(bottom, which)
      if which == outer || rim.is_empty() {
        continue
      }
      let mut under = None
      for e in rim {
        let p = top.edge_middle(e)
        if !below.hits_below(p, up).is_empty() {
          under = Some(p)
          break
        }
      }
      let standing = under is None
      let at = match under {
        Some(p) => p
        None => top.edge_middle(rim[0])
      }
      // Flat faces square to the weld with a hole in them: the top, or a step in the hole. The
      // stop met from outside the hole too is the top.
      let stop = match stops {
        Some(s) => s
        None => {
          let s = []
          for g in 0..<count {
            s.push(
              g != bottom &&
              top.brep.faces[g].loops.length() >= 2 &&
              top.square_level(g, up, at) is Some(_),
            )
          }
          stops = Some(s)
          s
        }
      }
      let (outside, outer_stops) = ([], [])
      top.reached(
        top.across_edges(top.loop_edges(bottom, outer), bottom),
        bottom,
        stop,
        outside,
        outer_stops,
      )
      let faces : Array[Int32] = []
      let mut met : Array[Int32] = []
      top.reached(top.across_edges(rim, bottom), bottom, stop, faces, met)
      for ;; {
        let steps = met.filter(g => {
          !outer_stops.contains(g) && !faces.contains(g)
        })
        if steps.is_empty() {
          break
        }
        for g in steps {
          met = met.filter(s => s != g)
          faces.push(g)
          for k in 0..<top.brep.faces[g].loops.length() {
            top.reached(
              top.across_edges(top.loop_edges(g, k), g),
              bottom,
              stop,
              faces,
              met,
            )
          }
        }
      }
      if picked is Some(p) && !faces.contains(p) {
        continue
      }
      let strict = picked is Some(_) && !standing
      if faces.any(f => outside.contains(f)) {
        if strict {
          not_a_hole(picked.unwrap_or(bottom))
        }
        continue
      }
      guard met is [end] && top.square_level(end, up, at) is Some(thickness) else {
        if strict {
          refuse("the hole has no single flat top face square to the weld")
        }
        continue
      }
      // a face above the one the parts meet at, as the ceiling of a counterbore from below
      if thickness <= ZONE {
        continue
      }
      let top_loops = []
      for k in 0..<top.brep.faces[end].loops.length() {
        if top
          .across_edges(top.loop_edges(end, k), end)
          .any(f => faces.contains(f)) {
          top_loops.push(k)
        }
      }
      let hole : Hole = {
        faces,
        top: end,
        top_loops,
        bottom,
        bottom_loop: which,
        thickness,
        up,
        at,
        standing,
      }
      if standing && !stands_in(top, below, hole) {
        continue
      }
      found.push(hole)
      if picked is Some(_) {
        return found
      }
    }
  }
  found
}

///|
fn[T] not_a_hole(face : Int32) -> T raise Refusal {
  refuse(
    "no hole at the pick (face \{face}): click the hole's wall or rim, the plate round it, or the part below through it",
  )
}

///|
/// Whether `below` stands in the hole: it reaches out past the bottom face and shares volume with
/// the hole.
fn stands_in(top : Part, below : Part, hole : Hole) -> Bool raise Refusal {
  let { up, at, thickness, .. } = hole
  let (lo, hi) = below.bounds()
  let height = (first : Vec3, other : Vec3) => {
    let end = (u : Double, a : Double, b : Double) => {
      if u > 0.0 {
        a
      } else {
        b
      }
    }
    dot(
      vec3(
        end(up.x, first.x, other.x),
        end(up.y, first.y, other.y),
        end(up.z, first.z, other.z),
      ) -
      at,
      up,
    )
  }
  let low = height(lo, hi)
  let high = height(hi, lo)
  // one that stands out at the top too is read from the side it stands out farther
  if low >= -ZONE || high - thickness > -low {
    return false
  }
  guard hole_filled(top, hole) is Some(fill) else { return false }
  match combined(fill, below, Intersection) {
    Some(common) => common.volume() > ZONE
    None => false
  }
}

///|
/// The body the hole's faces bound with two flat caps; `None` where they don't close.
fn hole_filled(top : Part, hole : Hole) -> Part? raise Refusal {
  let brep = top.brep
  let sides = brep.faces.map(_ => true)
  for shell in brep.shells {
    guard shell is Faces(faces~, ..) else { continue }
    for f in faces {
      sides[f.face] = f.forward
    }
  }
  let faces : Array[@brep.Face] = []
  let turned : Array[@brep.OrientedFace] = []
  // a cap lies in the plate's face, inside the loop: the loop runs the other way round it
  let cap = (face : Int32, which : Int32) => {
    guard brep.faces[face].loops[which] is Edges(edges~) else { return }
    turned.push({ face: faces.length(), forward: sides[face], })
    faces.push({
      ..brep.faces[face],
      loops: [Edges(edges=edges.rev().map(e => { ..e, forward: !e.forward, }))],
    })
  }
  cap(hole.bottom, hole.bottom_loop)
  for k in hole.top_loops {
    cap(hole.top, k)
  }
  for f in hole.faces {
    turned.push({ face: faces.length(), forward: !sides[f], })
    faces.push(brep.faces[f])
  }
  let edges = brep.edges.map(e => { ..e, uses: [], })
  for i, f in faces {
    for k, one in f.loops {
      guard one is Edges(edges=uses) else { continue }
      let n = uses.length()
      for step in 0..<n {
        let position = if turned[i].forward { step } else { n - 1 - step }
        let u = uses[position]
        edges[u.edge].uses.push({
          face: i,
          loop_: k,
          position,
          upper: !u.forward,
        })
      }
    }
  }
  if edges.any(e => e.uses.length() != 0 && e.uses.length() != 2) {
    return None
  }
  let whole : @brep.Brep = {
    ..brep,
    regions: [{ shells: [0], void_: false, }, { shells: [0], void_: false, }],
    shells: [Faces(faces=turned, wires=[])],
    faces,
    edges,
  }
  let body = made(() => {
    let body = @boolean.part(whole, [1]).brep
    body.validate_built()
    body
  })
  Some(Part::new("", body))
}

///|
/// How far under the hole the part below lies, once its face there is found flat, square to the
/// weld and under the whole hole.
fn floor_under(
  top : Part,
  below : Part,
  hole : Hole,
) -> Result[Double, String] raise Refusal {
  let { up, at, .. } = hole
  guard below.hits_below(at, up) is [first, ..] else { not_a_hole(hole.bottom) }
  let (floor, gap) = (first.face, first.distance)
  if below.square_level(floor, up, at) is None {
    refuse(
      "the floor under the hole, face \{floor} of the part below, is not flat and square to the weld",
    )
  }
  if dot(below.normal(floor, at - up.scale(gap)), up) <= 0.0 {
    refuse(
      "the part below reaches into the top part under the hole (face \{floor} of the part below)",
    )
  }
  let short : Result[Double, String] = Err(
    "the floor under the hole, face \{floor} of the part below, does not reach under the whole hole",
  )
  let loops = below.brep.faces[floor].loops
  let rims = []
  for i, e in below.brep.edges {
    if e.uses.filter(u => u.face == floor).length() == 1 {
      rims.push(below.rim(i))
    }
  }
  let round = []
  for e in top.loop_edges(hole.bottom, hole.bottom_loop) {
    let points = top.rim(e)
    round.push(points)
    if rims.any(rim => chains_apart(points, rim) <= gap + ZONE) {
      return short
    }
  }
  for k in 0..<loops.length() {
    guard below.loop_edges(floor, k) is [e, ..] else { continue }
    if goes_round(round, below.edge_middle(e), up) {
      return short
    }
  }
  Ok(gap)
}

///|
/// How far apart two chains of points are.
fn chains_apart(a : Array[Vec3], b : Array[Vec3]) -> Double {
  let mut least = @double.infinity
  for i in 0..<(a.length() - 1) {
    for j in 0..<(b.length() - 1) {
      least = least.min(segments_apart(a[i], a[i + 1], b[j], b[j + 1]))
    }
  }
  least
}

///|
/// How far apart two straight pieces are.
fn segments_apart(a : Vec3, b : Vec3, c : Vec3, d : Vec3) -> Double {
  let (u, v, w) = (b - a, d - c, a - c)
  let (uu, uv, vv) = (dot(u, u), dot(u, v), dot(v, v))
  let (uw, vw) = (dot(u, w), dot(v, w))
  let under = uu * vv - uv * uv
  if under > 1.0e-12 * uu * vv {
    let s = (uv * vw - vv * uw) / under
    let t = (uu * vw - uv * uw) / under
    if s >= 0.0 && s <= 1.0 && t >= 0.0 && t <= 1.0 {
      return length(w + u.scale(s) - v.scale(t))
    }
  }
  length(on_segment(a, c, d) - a)
  .min(length(on_segment(b, c, d) - b))
  .min(length(on_segment(c, a, b) - c))
  .min(length(on_segment(d, a, b) - d))
}

///|
/// Whether the chains, which close together, go round the line through `p` along `n`.
fn goes_round(chains : Array[Array[Vec3]], p : Vec3, n : Vec3) -> Bool {
  let x = beside_line(n)
  let y = cross(n, x)
  // how often a half line from the point crosses them
  let mut crossed = 0
  for points in chains {
    for i in 0..<(points.length() - 1) {
      let (a, b) = (points[i] - p, points[i + 1] - p)
      let (ax, ay, bx, by) = (dot(a, x), dot(a, y), dot(b, x), dot(b, y))
      if (ay > 0.0) != (by > 0.0) && ax + (bx - ax) * ay / (ay - by) > 0.0 {
        crossed += 1
      }
    }
  }
  crossed % 2 == 1
}

///|
/// The weld that fills the hole of `top` with the face `wall`, down to `below`.
fn plug_weld(
  top : Part,
  below : Part,
  wall : Int32,
  face : PlugFace,
) -> Filled raise Refusal {
  guard holes_over(top, below, Some(wall)) is [hole, ..] else {
    not_a_hole(wall)
  }
  let gap = if hole.standing {
    0.0
  } else {
    match floor_under(top, below, hole) {
      Ok(gap) => gap
      Err(why) => return Short(why)
    }
  }
  let open = "the hole's faces do not close into a solid"
  guard hole_filled(top, hole) is Some(fill) else { refuse(open) }
  let fill = if hole.standing {
    guard combined(fill, below, Difference) is Some(ring) else { refuse(open) }
    ring
  } else {
    fill
  }
  let body = if face.rise == 0.0 {
    fill
  } else {
    crowned(fill, hole, face.rise)
  }
  Fill(body~, gap=if gap > ZONE { Some(gap) } else { None })
}

///|
/// The fill with its top face raised by `rise` in the middle, or dished.
fn crowned(fill : Part, hole : Hole, rise : Double) -> Part raise Refusal {
  let { up, at, thickness: level, .. } = hole
  if -rise >= level {
    refuse("the depth reaches \{shown(level)} or past it")
  }
  let mut face = None
  for f in 0..<fill.brep.faces.length() {
    if fill.square_level(f, up, at) is Some(l) && (l - level).abs() <= ZONE {
      face = Some(f)
      break
    }
  }
  guard face is Some(face) else {
    refuse("the hole has no single flat top face square to the weld")
  }
  if fill.brep.faces[face].loops.length() > 1 {
    refuse("the weld's face: the face has holes, and a dome takes one outline")
  }
  if rise > 0.0 || fill.clear_below(face, up, level + rise, at) {
    return domed(fill, face, up, rise)
  }
  // a prism on the weld's outline, its lower face raised down, taken out of the fill
  let tool = made(() => {
    let sheet = @surfaces.open_sheet(fill.brep, f => {
        if f == face {
          Some({ origins: [], change: Kept, })
        } else {
          None
        }
      }).body
    @surfaces.thicken(sheet, level, false).body
  })
  let tool = Part::new("", tool)
  for f in 0..<tool.brep.faces.length() {
    if tool.square_level(f, up, at) is Some(l) && (l - level).abs() <= ZONE {
      let dished = domed(tool, f, -up, -rise)
      guard combined(fill, dished, Difference) is Some(left) else {
        refuse("the hole's faces do not close into a solid")
      }
      return left
    }
  }
  refuse("the hole has no single flat top face square to the weld")
}

///|
/// Whether the body has straight walls square to a flat face down to `least` over `at`, and
/// nothing else above that.
fn Part::clear_below(
  self : Part,
  face : Int32,
  up : Vec3,
  least : Double,
  at : Vec3,
) -> Bool raise Refusal {
  let edges = self.edges()
  let walls = []
  for e in edges {
    if e.0.contains(face) {
      for f in e.0 {
        if f != face && !walls.contains(f) {
          walls.push(f)
        }
      }
    }
  }
  for e in edges {
    if !e.0.contains(face) && e.1.any(p => dot(p - at, up) > least) {
      // a seam or a corner between two walls runs straight down
      let steep = e.1.length() >= 2 &&
        e.0.all(f => walls.contains(f)) &&
        length(cross(unit(e.1[e.1.length() - 1] - e.1[0]).unwrap_or(up), up)) <
        SQUARE
      if !steep {
        return false
      }
    }
  }
  for f in walls {
    for e in edges {
      if e.0.contains(f) {
        for p in e.1 {
          let square = match self.brep.faces[f].surface {
            Plane(..) | PlaneThrough(..) | Cylinder(..) =>
              dot(self.normal(f, p), up).abs() < SQUARE
            _ => false
          }
          if !square {
            return false
          }
        }
      }
    }
  }
  true
}

///|
/// A flat face raised by `rise` in the middle, dished where below 0: like a ball on a round face,
/// else like an ellipse.
fn domed(
  body : Part,
  face : Int32,
  out : Vec3,
  rise : Double,
) -> Part raise Refusal {
  let brep = made(() => {
    let build = (middle, spherical) => {
      @domes.domed(body.brep, face, out, middle, rise, spherical).body
    }
    let middle = @domes.middle(body.brep, face, out)
    let made = build(middle, true) catch {
      @domes.DomeError::Refused("a spherical dome needs a circular face") =>
        build(middle, false) catch {
          @domes.DomeError::Refused(why) => refuse("the weld's face: \{why}")
          e => raise e
        }
      @domes.DomeError::Refused(why) => refuse("the weld's face: \{why}")
      e => raise e
    }
    made.validate_built()
    made
  })
  Part::new("", brep)
}
