// Ruled Surface: a strip off a chain of edges, `crates/kernel-solidcore/src/surface_ruled.rs`. The original has
// SMLib sew the strips and revolve the cones; here `sew.mbt` and `revolve_sheet` do. Left out: the strips that
// follow their rulings within a tolerance (`ruled_surface_close`, of Surface Extend's law mode).

///|
/// Which way the straight lines of a ruled surface leave its edges.
pub(all) enum RuledMode {
  /// Along the normal of the face beside the edge.
  Normal
  /// Going on from that face.
  Tangent
  /// Turned from a reference direction, or from the normal.
  Angle(Double, @values.Vec3?)
  Direction(@values.Vec3)
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum RuledCorners {
  Mitre
  Round
}

///|
pub(all) struct Ruled {
  distance : Double
  mode : RuledMode
  flip : Bool
  corners : RuledCorners
  /// The face the directions are taken from, in all the pieces it is held in; none where it wasn't picked.
  face : Array[Int32]
}

///|
/// Samples along an edge when telling what its strip is.
const RULED_SAMPLES : Int32 = 16

///|
/// Rulings closer than this agree: their strips share a side.
const SAME_RULING : Double = 1.0e-7

///|
/// Weights of a far curve's terms: on the rulings' ends, bending, leaving along the chord, and going on smoothly.
const W_CLOSE : Double = 1.0

///|
const W_FAIR : Double = 1.0e-2

///|
const W_TANGENT : Double = 1.0e-2

///|
const W_JOIN : Double = 1.0e3

///|
const FAIR_PER_SPAN : Int32 = 4

///|
/// Most free control points one solve takes.
const MAX_FREE : Int32 = 1200

///|
/// A point of an edge with what is read there: the point, the edge's direction, the face's normal, the ruling.
priv struct Reading {
  p : @values.Vec3
  t : @values.Vec3
  n : @values.Vec3
  r : @values.Vec3
}

///|
/// How the rulings are read along one edge of the chain.
priv struct Rulings {
  base : Form
  chart : Chart
  surface : @brep.Surface
  forward : Bool
  face_left : Bool
  field : Ruled
}

///|
/// An affine map that takes each point of an edge to the end of its ruling.
priv enum RuledMap {
  Translate(@values.Vec3)
  /// Centre, axis, scale about the axis, and a shift.
  Radial(@values.Vec3, @values.Vec3, Double, @values.Vec3)
}

///|
priv struct Sampled {
  first : Reading
  last : Reading
  planar : Bool
  map : RuledMap?
}

///|
/// One end of a strip, the way the chain runs.
priv struct StripEnd {
  at_ : @values.Vec3
  ruling : @values.Vec3
  top : @values.Vec3
  tangent : @values.Vec3
  normal : @values.Vec3
}

///|
priv struct RuledStrip {
  edge : Int32
  base : Form
  top : Form
  /// In a plane: a point, the edge's direction and the ruling.
  plane : (@values.Vec3, @values.Vec3, @values.Vec3)?
  /// Flat on a straight edge: its far edge is the line between its corners.
  line : Bool
  /// The axis of a strip that is a piece of a cone.
  cone : (@values.Vec3, @values.Vec3)?
  start : StripEnd
  end : StripEnd
}

///|
/// How the strips meet at a corner of the chain, or end at an end of it.
priv enum Joint {
  /// One side, from the corner to its top.
  Shared(@values.Vec3, @values.Vec3)
  /// The corner, where the far edges meet, and the top of a curved strip's own side, coming in and going out.
  Mitred(@values.Vec3, @values.Vec3, @values.Vec3?, @values.Vec3?)
  /// The corner, the two tops, and the axis and angle of the turn from one to the other.
  Rounded(@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3, Double)
}

///|
/// A strip's far curve in the solve: its corners, and its inner points, given or unknown from `index` on.
priv struct Far {
  rulings : Rulings
  a : @values.Vec3
  b : @values.Vec3
  given : Array[@values.Vec3]?
  index : Int32
}

///|
/// A control point of a far curve: one of the unknowns, or where it is.
priv enum FarSlot {
  Unknown(Int32)
  Known(@values.Vec3)
}

///|
/// A surface of strips ruled from the chain of `body`'s edges picked by `picks`, each `distance` wide, joined at
/// the chain's corners. `handles` are the inner control points of the far curves of strips whose rulings turn
/// freely, one list an edge of the chain, or none for the curve worked out here.
pub fn ruled_surface(
  body : @brep.Brep,
  picks : Array[@values.Vec3],
  r : Ruled,
  handles : Array[Array[@values.Vec3]?],
) -> Made raise SurfacesError {
  let (strips, closed, eps) = ruled_strips(body, picks, r, handles)
  if strips.any(s => s.base.has_kink() || s.top.has_kink()) {
    raise NotCovered("a strip with a kink in its far edge")
  }
  let n = strips.length()
  let joints : Array[Joint] = []
  for j in 0..<(if closed { n } else { n + 1 }) {
    let incoming = if j > 0 {
      strips.get(j - 1)
    } else if closed {
      strips.last()
    } else {
      None
    }
    let outgoing = if closed || j < n { strips.get(j) } else { None }
    joints.push(ruled_joint(incoming, outgoing, r, eps))
  }
  let tolerance = fmax(eps * 1.0e3, body.tolerance)
  let net = Net::new(tolerance)
  let failed = []
  for j, s in strips {
    let (up_start, top_start) = at(joints, j).side(false, s)
    let (up_end, top_end) = at(joints, if closed { (j + 1) % n } else { j + 1 }).side(
      true, s,
    )
    if s.line && (top_end - top_start).dot(s.start.tangent) <= eps {
      raise Refused(
        "the corners cut a strip away entirely: try a shorter distance",
      )
    }
    let from : @brep.FaceHistory = {
      origins: [Edge(operand=0, edge=s.edge)],
      change: Generated,
    }
    match net.strip_face(s, up_start, up_end, top_start, top_end, from) {
      Proper => ()
      Backwards => failed.push(LOOP_BACKWARDS)
      Empty => {
        failed.push(LOOP_BACKWARDS)
        failed.push(LOOP_EMPTY)
      }
    }
  }
  for j, joint in joints {
    let near : Array[@brep.FaceOrigin] = []
    let before = if j > 0 { j - 1 } else if closed { n - 1 } else { -1 }
    if before >= 0 {
      near.push(Edge(operand=0, edge=at(strips, before).edge))
    }
    if j < n {
      near.push(Edge(operand=0, edge=at(strips, j).edge))
    }
    net.corner_faces(joint, { origins: near, change: Generated, })
  }
  if !failed.is_empty() {
    raise Unfit(
      "SMLib stitch: SMLib's check refuses the result: \{failed.length()} failed tests:\n\{failed.join("\n")}\nAssertValid skipped: ValidatePointers failed\n",
    )
  }
  net.sew(net.tolerance * 10.0)
  net.face_one_way()
  net.face_out(net.tolerance * 10.0)
  net.made()
}

///|
fn has_length(
  v : @values.Vec3,
  what : String,
) -> @values.Vec3 raise SurfacesError {
  let l = v.len()
  guard l > 1.0e-12 && l.is_finite() else {
    raise Refused("the \{what} has no length")
  }
  v.scale(1.0 / l)
}

///|
/// The strips on the picked chain, whether it closes, and the tolerance they are judged by (`planned`).
fn ruled_strips(
  body : @brep.Brep,
  picks : Array[@values.Vec3],
  r : Ruled,
  handles : Array[Array[@values.Vec3]?],
) -> (Array[RuledStrip], Bool, Double) raise SurfacesError {
  let d = r.distance
  if !(d.is_finite() && d > 0.0 && d < 1.0e6) {
    raise Refused("the ruled surface distance must be positive and finite")
  }
  if picks.is_empty() || picks.length() > 10_000 {
    raise Refused("pick the edges of a chain")
  }
  let mode = match r.mode {
    Angle(angle, reference) => {
      if !(angle.is_finite() && angle.abs() <= 2.0 * PI) {
        raise Refused(
          "the ruled surface angle must be finite, a full turn at most",
        )
      }
      match reference {
        Some(v) =>
          RuledMode::Angle(angle, Some(has_length(v, "reference direction")))
        None => Angle(angle, None)
      }
    }
    Direction(v) => Direction(has_length(v, "direction"))
    m => m
  }
  let field = { ..r, mode, }
  let size = placed_size(body)
  if handles.length() > 10_000 ||
    handles.any(h => {
      h is Some(h) && (h.length() > 100_000 || h.any(p => !is_whole(p)))
    }) {
    raise Refused(
      "a ruled surface's far-curve handles must be finite points, a list per edge",
    )
  }
  let eps = 1.0e-9 * (1.0 + size + d)
  let (chain, closed) = bnet_chained(body, bnet_picked(body, picks, false))
  let n = chain.length()
  let net = Net::new(0.0)
  net.add(body, i => Some(same_face(0, i, Kept))) |> ignore
  // the faces beside each edge, and whether the face's loop runs along it the way the chain does
  let around : Array[Array[(Int32, Bool)]] = chain.map(c => {
    let list = []
    for i, f in body.faces {
      for l in f.loops {
        if l is Edges(edges=uses) {
          for u in uses {
            if u.edge == c.0 {
              list.push((i, u.forward == c.1))
            }
          }
        }
      }
    }
    list
  })
  let count = body.faces.map(_ => 0)
  for list in around {
    for x in list {
      count[x.0] += 1
    }
  }
  let charts : Map[Int32, Chart] = Map([])
  for list in around {
    for x in list {
      if !charts.contains(x.0) {
        charts[x.0] = at(net.faces, x.0).any_chart()
      }
    }
  }
  let normal = (face : Int32, p : @values.Vec3) => {
    match charts.get(face) {
      Some(chart) =>
        ruled_normal(
          chart,
          at(net.faces, face).parameters(),
          at(net.faces, face).forward,
          p,
        )
      None => None
    }
  }
  let chosen : Array[Int32?] = around.map(list => {
    list.search_by(x => r.face.contains(x.0))
  })
  if chosen.all(c => c is None) {
    for j, list in around {
      let mut best : Int32? = None
      for k, x in list {
        let better = match best {
          None => true
          Some(b) => {
            let y = list[b]
            count[x.0] > count[y.0] || (count[x.0] == count[y.0] && x.0 <= y.0)
          }
        }
        if better {
          best = Some(k)
        }
      }
      chosen[j] = best
    }
  }
  let bases = []
  for c in chain {
    bases.push(ruled_base(at(body.edges, c.0), c.1))
  }
  // carried on from a chosen neighbour across the corner they share
  for _ in 0..<n {
    let mut changed = false
    for j in 0..<n {
      if chosen[j] is Some(_) {
        continue
      }
      let before = if j > 0 { j - 1 } else if closed { n - 1 } else { -1 }
      let after = if j + 1 < n { j + 1 } else if closed { 0 } else { -1 }
      for
        side in [
          (before, bases[j].along(0.0).0),
          (after, bases[j].along(1.0).0),
        ] {
        let (k, p) = side
        guard chosen[j] is None && k >= 0 && chosen[k] is Some(slot) else {
          continue
        }
        guard normal(at(around, k)[slot].0, p) is Some(want) else { continue }
        let mut best = @double.neg_infinity
        for q, x in around[j] {
          let dot = match normal(x.0, p) {
            Some(m) => m.dot(want)
            None => @double.neg_infinity
          }
          if chosen[j] is None || dot >= best {
            best = dot
            chosen[j] = Some(q)
          }
        }
        changed = changed || chosen[j] is Some(_)
      }
    }
    if !changed {
      break
    }
  }
  let sides : Array[(Int32, Bool, Bool)] = []
  for j, k in chosen {
    guard k is Some(k) else {
      raise Refused("a picked edge has no face beside it")
    }
    let (face, along) = at(at(around, j), k)
    let forward = at(net.faces, face).forward
    sides.push((face, forward, along == forward))
  }
  let rulings_on = (bases : Array[Form], k : Int32) => {
    let (face, forward, face_left) = at(sides, k)
    guard charts.get(face) is Some(chart) else {
      raise Broken("a face's chart")
    }
    (
      {
        base: at(bases, k),
        chart,
        surface: at(net.faces, face).parameters(),
        forward,
        face_left,
        field,
      } : Rulings)
  }
  let sampled = []
  for k in 0..<n {
    sampled.push(Sampled::of(rulings_on(bases, k), eps))
  }
  // a free strip's edge on the knots its far curve needs: a straight one as a cubic, none with a joint it runs over
  for k, s in sampled {
    if s.map is None {
      let c = cubic_if_straight(bases[k])
      let given = handles.get(k) is Some(Some(g)) &&
        g.length() + 2 == c.points.length()
      bases[k] = if given { c } else { without_smooth_joints(c, eps) }
    }
  }
  let smooth = []
  for k in 0..<n {
    let next = (k + 1) % n
    smooth.push(
      (closed || k + 1 < n) &&
      sampled[k].last.t.dot(sampled[next].first.t) > @det.cos(1.0e-3) &&
      (sampled[k].last.r - sampled[next].first.r).len() <= SAME_RULING,
    )
  }
  let corner = (x : Reading) => x.p + x.r.scale(d)
  let exact : Array[Form?] = sampled.mapi((k, s) => {
    match s.map {
      Some(m) => Some(bases[k].mapped(p => m.apply(p)))
      None => None
    }
  })
  let fars : Array[Far?] = []
  let mut index = 0
  for k, s in sampled {
    let given = handles.get(k).unwrap_or(None)
    if s.map is Some(_) {
      if given is Some(_) {
        raise Refused(
          "edge \{k + 1} of the chain has an exact strip: it takes no far-curve handles",
        )
      }
      fars.push(None)
      continue
    }
    let inner = Int32::max(bases[k].points.length() - 2, 0)
    if given is Some(g) && g.length() + 2 != bases[k].points.length() {
      raise Refused(
        "edge \{k + 1} of the chain takes \{inner} far-curve handles",
      )
    }
    fars.push(
      Some({
        rulings: rulings_on(bases, k),
        a: corner(s.first),
        b: corner(s.last),
        given,
        index,
      }),
    )
    if given is None {
      index += inner
    }
  }
  let tops = far_curves(fars, exact, smooth)
  let strips = []
  for k, s in sampled {
    guard (match exact[k] {
        Some(t) => Some(t)
        None => tops[k]
      })
      is Some(top) else {
      raise Broken("a strip without its far edge")
    }
    strips.push(RuledStrip::new(chain[k].0, bases[k], top, s, d))
  }
  (strips, closed, eps)
}

///|
/// The unit normal of a face at its surface's point nearest `p` (`normal_at`).
fn ruled_normal(
  chart : Chart,
  surface : @brep.Surface,
  forward : Bool,
  p : @values.Vec3,
) -> @values.Vec3? raise SurfacesError {
  let uv = chart.own(chart.find(p))
  let (_, su, sv) = surface_at(surface, uv.x, uv.y)
  let n = su.cross(sv)
  let l = n.len()
  if l > 1.0e-12 && l.is_finite() {
    Some(n.scale((if forward { 1.0 } else { -1.0 }) / l))
  } else {
    None
  }
}

///|
/// An edge as a spline run the way the chain runs along it, an arc a rational quadratic of a quarter turn or less a
/// span (`base_curve`).
fn ruled_base(e : @brep.Edge, forward : Bool) -> Form raise SurfacesError {
  let c = match e.curve {
    Circle(frame~, radius~) => ruled_conic(e, frame, (radius, radius))
    Ellipse(frame~, radii~) => ruled_conic(e, frame, radii)
    Polyline(points~) if points.length() >= 2 => {
      let last = points.length() - 1
      {
        knots: [
          0.0,
          ..Array::makei(points.length(), i => i.to_double()),
          last.to_double(),
        ],
        points: points.map(p => hp(p, 1.0)),
      }
    }
    SurfaceIntersection(..) =>
      raise Refused(
        "not supported yet: a ruled surface on a traced intersection edge",
      )
    _ => form_of(e.parameters(), e.interval)
  }
  if forward {
    c
  } else {
    c.back()
  }
}

///|
/// An edge along a circle or an ellipse as `conic` writes its arc, from the angles of its ends.
fn ruled_conic(
  e : @brep.Edge,
  frame : @brep.Frame,
  radii : (Double, Double),
) -> Form raise SurfacesError {
  let (t0, t1) = match e.nurbs {
    None => e.interval
    Some(c) => {
      let angle = (p : @values.Vec3) => {
        let d = p - frame.origin
        @det.atan2(d.dot(frame.y_axis) / radii.1, d.dot(frame.x_axis) / radii.0)
      }
      let (a, b) = e.interval
      // the turn, by quarters of the way: each is less than half of it
      let start = angle(curve_at(c, a).0)
      let mut turned = 0.0
      let mut last = start
      for i in 1..<=8 {
        let now = angle(curve_at(c, a + (b - a) * (i.to_double() / 8.0)).0)
        turned += turn_to(last, now)
        last = now
      }
      if (turned.abs() - 2.0 * PI).abs() < 1.0e-9 {
        turned = if turned > 0.0 { 2.0 * PI } else { -2.0 * PI }
      }
      (start, start + turned)
    }
  }
  let m = Int32::max(((t1 - t0).abs() / (PI / 2.0) - 1.0e-9).ceil().to_int(), 1)
  let step = (t1 - t0) / m.to_double()
  let w = @det.cos(step / 2.0)
  let place = (a : Double, s : Double) => {
    let (sin, cos) = @det.sin_cos(a)
    frame.origin +
    frame.x_axis.scale(radii.0 * cos * s) +
    frame.y_axis.scale(radii.1 * sin * s)
  }
  // the parameter grows along the arc, whichever way its angle does
  let along = (t1 - t0).abs()
  let knots = [0.0, 0.0, 0.0]
  let points = [hp(place(t0, 1.0), 1.0)]
  for j in 0..<m {
    let from = t0 + step * j.to_double()
    points.push(hp(place(from + step / 2.0, 1.0 / w), w))
    points.push(hp(place(from + step, 1.0), 1.0))
    let u = along * (j + 1).to_double() / m.to_double()
    if j + 1 < m {
      knots.push(u)
      knots.push(u)
    } else {
      knots.append([along, along, along])
    }
  }
  { knots, points, }
}

///|
/// A straight edge as the cubic it also is; any other curve as it is.
fn cubic_if_straight(c : Form) -> Form {
  guard c is { knots: [a, _, _, z], points: [p, q], } else { return c }
  let mix = (s : Double) => {
    (
      {
        x: p.x * (1.0 - s) + q.x * s,
        y: p.y * (1.0 - s) + q.y * s,
        z: p.z * (1.0 - s) + q.z * s,
        w: p.w * (1.0 - s) + q.w * s,
      } : @geom.HPoint)
  }
  {
    knots: [a, a, a, a, z, z, z, z],
    points: [p, mix(1.0 / 3.0), mix(2.0 / 3.0), q],
  }
}

///|
/// `c` less one copy of each inner knot it has as often as its degree, where that moves it by `tol` at most: a
/// curve on its knots may turn a corner there. At such a knot the removal drops the one control point on it (The
/// NURBS Book, A5.8), and how far that point is from where the other two put it bounds the move.
fn without_smooth_joints(c : Form, tol : Double) -> Form raise SurfacesError {
  if !c.is_plain() {
    return c
  }
  let p = c.degree()
  let mut knots = c.knots.copy()
  let mut points = c.points.copy()
  let (lo, hi) = (at(knots, p), at(knots, points.length()))
  let mut i = p + 1
  while i < points.length() {
    let t = at(knots, i)
    let mut last = i
    while last + 1 < knots.length() && knots[last + 1] == t {
      last += 1
    }
    if t > lo && t < hi && last - i + 1 == p && p >= 2 {
      let k = last - p
      let share = (t - at(knots, k)) / (at(knots, k + p + 1) - at(knots, k))
      let want = plain(at(points, k + 1)).scale(share) +
        plain(at(points, k - 1)).scale(1.0 - share)
      if want.dist(plain(at(points, k))) <= tol {
        knots = [..knots[:last].to_owned(), ..knots[last + 1:]]
        points = [..points[:k].to_owned(), ..points[k + 1:]]
        last -= 1
      }
    }
    i = last + 1
  }
  { knots, points, }
}

///|
/// Whether a curve turns by more than a degree at an inner knot it has as often as its degree. SMLib's check
/// refuses a surface or an edge that does.
fn Form::has_kink(self : Form) -> Bool raise SurfacesError {
  let p = self.degree()
  let knots = self.knots
  let mut i = p + 1
  while i < self.points.length() {
    let t = at(knots, i)
    let mut last = i
    while last + 1 < knots.length() && knots[last + 1] == t {
      last += 1
    }
    if last - i + 1 >= p && last < self.points.length() {
      let k = last - p
      let mid = plain(at(self.points, k))
      let before = mid - plain(at(self.points, k - 1))
      let after = plain(at(self.points, k + 1)) - mid
      let size = before.len() * after.len()
      if size > 1.0e-18 && before.dot(after) < 0.9998477 * size {
        return true
      }
    }
    i = last + 1
  }
  false
}

///|
/// The point and derivative a fraction `f` of the way along a curve (`point_tangent`).
fn Form::along(
  self : Form,
  f : Double,
) -> (@values.Vec3, @values.Vec3) raise SurfacesError {
  let (a, b) = (at(self.knots, 0), at(self.knots, self.knots.length() - 1))
  curve_at(self.curve(), a + (b - a) * f)
}

///|
fn Form::mapped(self : Form, f : (@values.Vec3) -> @values.Vec3) -> Form {
  { ..self, points: self.points.map(p => hp(f(plain(p)), p.w)), }
}

///|
fn RuledMap::apply(self : RuledMap, p : @values.Vec3) -> @values.Vec3 {
  match self {
    Translate(v) => p + v
    Radial(c, a, scale, shift) => {
      let q = p - c
      let along = q.dot(a)
      c + (q - a.scale(along)).scale(scale) + a.scale(along) + shift
    }
  }
}

///|
/// The unit ruling where the edge runs along `t`, the face's normal is `n` and `out` points off the face.
fn Ruled::ruling(
  self : Ruled,
  t : @values.Vec3,
  n : @values.Vec3,
  out : @values.Vec3,
) -> @values.Vec3 raise SurfacesError {
  let dir = match self.mode {
    Normal => n
    Tangent => out
    Angle(angle, reference) => {
      let r = reference.unwrap_or(n)
      let r = r - t.scale(r.dot(t))
      let l = r.len()
      guard l > 1.0e-12 else {
        raise Refused("the reference direction runs along an edge")
      }
      let r = r.scale(1.0 / l)
      // square to the reference and the edge, turned off the face
      let w = t.cross(r)
      let w = if w.dot(out + n) < 0.0 { -w } else { w }
      r.scale(@det.cos(angle)) + w.scale(@det.sin(angle))
    }
    Direction(v) => v
  }
  let dir = if self.flip { -dir } else { dir }
  if dir.cross(t).len() < 1.0e-6 {
    raise Refused("the strip would run along an edge: pick another direction")
  }
  dir
}

///|
fn Rulings::reading(self : Rulings, f : Double) -> Reading raise SurfacesError {
  let (p, der) = self.base.along(f)
  let l = der.len()
  guard l > 1.0e-12 else {
    raise Refused("a picked edge has a point with no direction")
  }
  let t = der.scale(1.0 / l)
  guard ruled_normal(self.chart, self.surface, self.forward, p) is Some(n) else {
    raise Refused(
      "the face beside an edge has a point with no normal there: not supported yet",
    )
  }
  let out = if self.face_left { t.cross(n) } else { n.cross(t) }
  let l = out.len()
  guard l > 1.0e-12 else {
    raise Refused("the face beside an edge runs along it")
  }
  { p, t, n, r: self.field.ruling(t, n, out.scale(1.0 / l)), }
}

///|
fn Rulings::end_at(
  self : Rulings,
  f : Double,
) -> @values.Vec3 raise SurfacesError {
  let x = self.reading(f)
  x.p + x.r.scale(self.field.distance)
}

///|
fn Sampled::of(rulings : Rulings, eps : Double) -> Sampled raise SurfacesError {
  let d = rulings.field.distance
  let samples = []
  for k in 0..<RULED_SAMPLES {
    samples.push(
      rulings.reading(k.to_double() / (RULED_SAMPLES - 1).to_double()),
    )
  }
  let first = at(samples, 0)
  let last = at(samples, RULED_SAMPLES - 1)
  let nn = first.t.cross(first.r)
  let l = nn.len()
  let planar = l > 1.0e-12 &&
    samples.all(s => {
      let off = (q : @values.Vec3) => (q - first.p).dot(nn).abs() / l
      off(s.p) <= eps && off(s.p + s.r.scale(d)) <= eps
    })
  { first, last, planar, map: ruled_map(samples, d, eps), }
}

///|
/// The affine map the rulings make of the sampled edge, if one does (`affine`).
fn ruled_map(
  samples : Array[Reading],
  d : Double,
  eps : Double,
) -> RuledMap? raise SurfacesError {
  let first = at(samples, 0)
  if samples.all(s => (s.r - first.r).len() * d <= eps) {
    return Some(Translate(first.r.scale(d)))
  }
  let k = samples.length()
  let a = at(samples, k / 6).p
  let u = at(samples, k / 2).p - a
  let v = at(samples, k - 1 - k / 6).p - a
  let w = u.cross(v)
  let ww = w.dot(w)
  guard ww > 1.0e-24 else { return None }
  let centre = a +
    (v.cross(w).scale(u.dot(u)) + w.cross(u).scale(v.dot(v))).scale(
      1.0 / (2.0 * ww),
    )
  let axis = w.scale(1.0 / w.len())
  let radius = (a - centre).len()
  let mut radial : Double? = None
  let mut along : Double? = None
  for s in samples {
    let q = s.p - centre
    if q.dot(axis).abs() > eps || (q.len() - radius).abs() > eps {
      return None
    }
    let rho = q.scale(1.0 / q.len())
    let (x, y) = (s.r.dot(rho) * d, s.r.dot(axis) * d)
    if (s.r.dot(s.t) * d).abs() > eps ||
      (radial is Some(x0) && (x - x0).abs() > eps) ||
      (along is Some(y0) && (y - y0).abs() > eps) {
      return None
    }
    if radial is None {
      radial = Some(x)
      along = Some(y)
    }
  }
  guard (radial, along) is (Some(x), Some(y)) else { return None }
  Some(Radial(centre, axis, 1.0 + x / radius, axis.scale(y)))
}

///|
fn RuledStrip::new(
  edge : Int32,
  base : Form,
  top : Form,
  s : Sampled,
  d : Double,
) -> RuledStrip raise SurfacesError {
  let tangent = (f : Double) => {
    let t = top.along(f).1
    let l = t.len()
    if l > 1.0e-12 {
      t.scale(1.0 / l)
    } else {
      s.first.t
    }
  }
  let end = (x : Reading, f : Double) => {
    (
      {
        at_: x.p,
        ruling: x.r,
        top: x.p + x.r.scale(d),
        tangent: tangent(f),
        normal: x.n,
      } : StripEnd)
  }
  {
    edge,
    base,
    top,
    plane: if s.planar {
      Some((s.first.p, s.first.t, s.first.r))
    } else {
      None
    },
    line: s.planar &&
    base.degree() == 1 &&
    base.points.length() == 2 &&
    s.map is Some(_),
    cone: match s.map {
      Some(Radial(c, a, scale, _)) if !s.planar && (scale - 1.0).abs() > 1.0e-12 =>
        Some((c, a))
      _ => None
    },
    start: end(s.first, 0.0),
    end: end(s.last, 1.0),
  }
}

///|
fn ruled_joint(
  a : RuledStrip?,
  b : RuledStrip?,
  r : Ruled,
  eps : Double,
) -> Joint raise SurfacesError {
  let (sa, sb) = match (a, b) {
    (Some(a), Some(b)) => (a, b)
    (Some(a), None) => return Shared(a.end.at_, a.end.top)
    (None, Some(b)) => return Shared(b.start.at_, b.start.top)
    (None, None) => raise Broken("a corner without strips")
  }
  let (ea, eb) = (sa.end, sb.start)
  let vertex = ea.at_
  if (ea.ruling - eb.ruling).len() <= SAME_RULING {
    return Shared(vertex, (ea.top + eb.top).scale(0.5))
  }
  let refuse = (what : String) => {
    SurfacesError::Refused("\{what} at the corner at \{say_point(vertex)}")
  }
  let inside = eb.ruling.dot(ea.tangent) - ea.ruling.dot(eb.tangent) < -1.0e-9
  if r.corners == Mitre || inside {
    // where the far edges, carried on straight, meet
    let (p, q, u, v) = (ea.top, eb.top, ea.tangent, eb.tangent)
    let w = p - q
    let (uu, uv, vv, uw, vw) = (
      u.dot(u),
      u.dot(v),
      v.dot(v),
      u.dot(w),
      v.dot(w),
    )
    let den = uu * vv - uv * uv
    let (lam, mu) = ((uv * vw - vv * uw) / den, (uu * vw - uv * uw) / den)
    let (x, y) = (p + u.scale(lam), q + v.scale(mu))
    guard den >= 1.0e-12 &&
      x.dist(y) <= eps * 100.0 &&
      lam.abs() < 1.0e3 * (1.0 + ea.at_.dist(ea.top)) else {
      raise refuse("the strips' far edges don't meet: try round corners,")
    }
    let concave = lam < 0.0 && mu > 0.0
    if !((lam > 0.0 && mu < 0.0) || concave) {
      raise refuse("the strips cross")
    }
    if concave && !(sa.line && sb.line) {
      raise refuse("not supported yet: cutting back a curved strip")
    }
    let own = (s : RuledStrip, e : StripEnd) => {
      if s.plane is None {
        Some(e.top)
      } else {
        None
      }
    }
    return Mitred(vertex, (x + y).scale(0.5), own(sa, ea), own(sb, eb))
  }
  let axes : Array[@values.Vec3] = []
  if r.mode is Angle(_, Some(reference)) {
    axes.push(has_length(reference, "reference direction"))
  }
  let n = ea.normal + eb.normal
  if n.len() > 1.0e-12 {
    axes.push(n.scale(1.0 / n.len()))
  }
  let flat = (x : @values.Vec3, ax : @values.Vec3) => x - ax.scale(x.dot(ax))
  let axis = match
    axes
    .iter()
    .find_first(ax => {
      (ea.ruling.dot(ax) - eb.ruling.dot(ax)).abs() <= 1.0e-9 &&
      flat(ea.ruling, ax).len() > 1.0e-6 &&
      flat(eb.ruling, ax).len() > 1.0e-6
    }) {
    Some(ax) => ax
    None => {
      let c = ea.ruling.cross(eb.ruling)
      let l = c.len()
      guard l > 1.0e-12 else {
        raise refuse("the strips turn back on each other")
      }
      c.scale(1.0 / l)
    }
  }
  let (pa, pb) = (flat(ea.ruling, axis), flat(eb.ruling, axis))
  let turn = @det.atan2(pa.cross(pb).dot(axis), pa.dot(pb))
  let (axis, turn) = if turn < 0.0 { (-axis, -turn) } else { (axis, turn) }
  guard turn > 1.0e-9 && turn < PI - 1.0e-6 else {
    raise refuse("the strips turn back on each other")
  }
  Rounded(vertex, ea.top, eb.top, axis, turn)
}

///|
/// The points the side of a strip runs through from the corner up, and where its far edge starts or ends.
fn Joint::side(
  self : Joint,
  incoming : Bool,
  s : RuledStrip,
) -> (Array[@values.Vec3], @values.Vec3) {
  match self {
    Shared(at_, top) => ([at_, top], top)
    Rounded(at_, a, b, _, _) => {
      let top = if incoming { a } else { b }
      ([at_, top], top)
    }
    Mitred(at_, m, a, b) =>
      match (if incoming { a } else { b }) {
        Some(top) => ([at_, top], top)
        None =>
          if s.line {
            ([at_, m], m)
          } else {
            // flat under a curved far edge: on along the mitre's far edge to it
            let top = if incoming { s.end.top } else { s.start.top }
            ([at_, m, top], top)
          }
      }
  }
}

///|
/// A new vertex of the net.
fn Net::point_at(self : Net, p : @values.Vec3) -> Int32 {
  self.vertices.push({ point: p, tolerance: self.tolerance, })
  self.vertices.length() - 1
}

///|
/// Adds a face of `surface` round the loop `ring`: each side's curve, its ends, whether the loop runs along it and
/// its trim.
fn Net::ringed(
  self : Net,
  surface : @brep.Surface,
  domain : ((Double, Double), (Double, Double))?,
  ring : Array[(Form, (Int32, Int32), Bool, @brep.Curve2)],
  from : @brep.FaceHistory,
) -> Unit raise SurfacesError {
  let uses = []
  for side in ring {
    let (form, ends, forward, pcurve) = side
    self.edges.push(edge_along(form, ends, self.tolerance))
    uses.push({ edge: self.edges.length() - 1, forward, pcurve, })
  }
  let domain = match domain {
    Some(d) => d
    None => self.tight_box(uses)
  }
  self.faces.push({
    surface,
    nurbs: None,
    domain,
    loops: [uses],
    forward: true,
    from,
  })
}

///|
fn line_form(a : @values.Vec3, b : @values.Vec3) -> Form {
  { knots: [0.0, 0.0, 1.0, 1.0], points: [hp(a, 1.0), hp(b, 1.0)], }
}

///|
/// A flat face round `ring`, whose curves and ends are given, on the plane at `o` along `t` and towards `r`.
fn Net::flat_ring(
  self : Net,
  plane : (@values.Vec3, @values.Vec3, @values.Vec3),
  ring : Array[(Form, (Int32, Int32), Bool)],
  from : @brep.FaceHistory,
) -> Unit raise SurfacesError {
  let (o, t, r) = plane
  let x = unit_of(t)
  let y = unit_of(r - x.scale(r.dot(x)))
  self.ringed(
    Plane(origin=o, u_axis=x, v_axis=y),
    None,
    ring.map(s => (s.0, s.1, s.2, s.0.on_plane(o, x, y))),
    from,
  )
}

///|
/// How the loop round a flat strip runs about its plane's normal: SMLib's check wants it counter-clockwise.
/// Where the edge runs back along its rulings, the parts of the strip count against each other.
priv enum Turns {
  Proper
  Backwards
  Empty
}

///|
const LOOP_BACKWARDS : String = "SmTrimmingTools::Test #3 Loop Orientation: Face Loop has bad orientation [owner SmFace]"

///|
const LOOP_EMPTY : String = "SmTrimmingTools::Test #4 Loop Orientation: Face Loop has zero area [owner SmFace]"

///|
fn ring_turns(
  plane : (@values.Vec3, @values.Vec3, @values.Vec3),
  ring : Array[(Form, Bool)],
) -> Turns raise SurfacesError {
  let (o, t, r) = plane
  let normal = unit_of(t.cross(r))
  let mut sum = 0.0
  let mut size = 0.0
  for x in ring {
    let (c, forward) = x
    let steps = if c.points.length() == 2 { 1 } else { 256 }
    let mut last = c.along(0.0).0 - o
    for i in 1..<=steps {
      let next = c.along(i.to_double() / steps.to_double()).0 - o
      let part = last.cross(next).dot(normal)
      sum += if forward { part } else { -part }
      size = fmax(size, next.dot(next))
      last = next
    }
  }
  if sum.abs() <= 1.0e-9 * size {
    Empty
  } else if sum < 0.0 {
    Backwards
  } else {
    Proper
  }
}

///|
/// The strip's face (`Strip::face`): along the edge, up its end's side, back along the far edge, down its start's.
fn Net::strip_face(
  self : Net,
  s : RuledStrip,
  up_start : Array[@values.Vec3],
  up_end : Array[@values.Vec3],
  top_start : @values.Vec3,
  top_end : @values.Vec3,
  from : @brep.FaceHistory,
) -> Turns raise SurfacesError {
  if s.cone is Some((c, axis)) &&
    up_start.length() == 2 &&
    up_end.length() == 2 &&
    s.turned(c, axis, top_start) is Some(made) {
    self.add(made, _ => Some(from)) |> ignore
    return Proper
  }
  let (bs, be) = (s.base.along(0.0).0, s.base.along(1.0).0)
  // on a closed edge the strip closes round: its two sides are one line, on the same vertices
  let round = up_start.length() == up_end.length() &&
    up_start.mapi((i, p) => p.dist(at(up_end, i)) <= self.tolerance).all(x => x)
  let first = self.point_at(bs)
  let corner = (first, if round { first } else { self.point_at(be) })
  let up = (points : Array[@values.Vec3], start : Int32, known) => {
    let sides : Array[(Form, (Int32, Int32))] = []
    let mut v = start
    for i in 1..<points.length() {
      let next = match known {
        Some(done) => at(done, i - 1)
        None => self.point_at(points[i])
      }
      sides.push((line_form(points[i - 1], points[i]), (v, next)))
      v = next
    }
    (sides, v)
  }
  let (ends, end_top) = up(up_end, corner.1, None)
  let known = if round { Some(ends.map(x => x.1.1)) } else { None }
  let (starts, start_top) = up(up_start, corner.0, known)
  let top = if s.line { line_form(top_start, top_end) } else { s.top }
  match s.plane {
    Some(plane) => {
      let ring = [(s.base, corner, true)]
      for x in ends {
        ring.push((x.0, x.1, true))
      }
      ring.push((top, (start_top, end_top), false))
      for x in starts.rev() {
        ring.push((x.0, x.1, false))
      }
      let turns = ring_turns(plane, ring.map(x => (x.0, x.2)))
      self.flat_ring(plane, ring, from)
      return turns
    }
    None => {
      let k = s.base.knots
      let (u0, u1) = (at(k, 0), at(k, k.length() - 1))
      let straight = (u, p, over) => uv_line(v2(u, p), v2(u, 1.0 - p), over)
      let ring = [
        (s.base, corner, true, uv_line(v2(u0, 0.0), v2(u1, 0.0), (u0, u1))),
      ]
      for x in ends {
        ring.push((x.0, x.1, true, straight(u1, 0.0, (0.0, 1.0))))
      }
      ring.push(
        (
          top,
          (start_top, end_top),
          false,
          uv_line(v2(u0, 1.0), v2(u1, 1.0), (u0, u1)),
        ),
      )
      for x in starts.rev() {
        ring.push((x.0, x.1, false, straight(u0, 0.0, (0.0, 1.0))))
      }
      let rows = []
      for i, p in s.base.points {
        rows.push([p, at(top.points, i)])
      }
      let v_knots = [0.0, 0.0, 1.0, 1.0]
      let surface : @brep.Surface = if s.base.is_plain() {
        Spline(u_knots=k, v_knots~, points=rows.map(row => row.map(plain)))
      } else {
        RationalSpline(u_knots=k, v_knots~, homogeneous=rows)
      }
      self.ringed(surface, Some(((u0, u1), (0.0, 1.0))), ring, from)
      Proper
    }
  }
}

///|
/// The side from `foot` on the axis's circle (or on the axis) to `top`, turned about the axis through `c` by `turn`,
/// right-handed.
fn turned_side(
  c : @values.Vec3,
  axis : @values.Vec3,
  foot : @values.Vec3,
  top : @values.Vec3,
  turn : Double,
) -> @brep.Brep raise SurfacesError {
  let flat = (p : @values.Vec3) => {
    let q = p - c
    q - axis.scale(q.dot(axis))
  }
  let way = if flat(foot).len() > flat(top).len() {
    flat(foot)
  } else {
    flat(top)
  }
  let x = unit_of(way)
  let place = (p : @values.Vec3) => v2((p - c).dot(x), (p - c).dot(axis))
  // the plane's normal, x crossed with the axis, points against the turn. A strip alone faces as its cone does,
  // out of it
  revolve_sheet(
    { origin: c, x, y: axis, },
    [[Line(a=place(foot), b=place(top))]],
    v2(0.0, 0.0),
    v2(0.0, 1.0),
    0.0,
    -turn,
    own_sides=true,
  ).body
}

///|
/// A strip on a cone as its start's side turned through the arc's angle (`Strip::revolved`).
fn RuledStrip::turned(
  self : RuledStrip,
  c : @values.Vec3,
  axis : @values.Vec3,
  top_start : @values.Vec3,
) -> @brep.Brep? raise SurfacesError {
  let bs = self.base.along(0.0).0
  let be = self.base.along(1.0).0
  let flat = (p : @values.Vec3) => {
    let q = p - c
    q - axis.scale(q.dot(axis))
  }
  let angle_to = (p : @values.Vec3) => {
    let (a, b) = (flat(bs), flat(p))
    @det.atan2(a.cross(b).dot(axis), a.dot(b))
  }
  let half = angle_to(self.base.along(0.5).0)
  let end = angle_to(be)
  let turn = if bs.dist(be) <= 1.0e-9 * (1.0 + flat(bs).len()) {
    if half < 0.0 {
      -2.0 * PI
    } else {
      2.0 * PI
    }
  } else if half > 0.0 && end < 0.0 {
    end + 2.0 * PI
  } else if half < 0.0 && end > 0.0 {
    end - 2.0 * PI
  } else {
    end
  }
  if top_start.dist(bs) <= 1.0e-12 {
    return None
  }
  Some(turned_side(c, axis, bs, top_start, turn))
}

///|
/// A corner's own faces: a round one's sector, a mitre's triangles.
fn Net::corner_faces(
  self : Net,
  joint : Joint,
  from : @brep.FaceHistory,
) -> Unit raise SurfacesError {
  let triangle = (a : @values.Vec3, b : @values.Vec3, c : @values.Vec3) => {
    let v = [self.point_at(a), self.point_at(b), self.point_at(c)]
    self.flat_ring(
      (a, b - a, c - a),
      [
        (line_form(a, b), (v[0], v[1]), true),
        (line_form(b, c), (v[1], v[2]), true),
        (line_form(c, a), (v[2], v[0]), true),
      ],
      from,
    )
  }
  match joint {
    Shared(_, _) => ()
    Mitred(at_, m, a, b) => {
      if a is Some(top) {
        triangle(at_, m, top)
      }
      if b is Some(top) {
        triangle(at_, top, m)
      }
    }
    Rounded(at_, a, _, axis, turn) =>
      self.add(turned_side(at_, axis, at_, a, turn), _ => Some(from)) |> ignore
  }
}

///|
fn Far::slot(self : Far, i : Int32) -> FarSlot raise SurfacesError {
  let n = self.rulings.base.points.length()
  if i == 0 {
    Known(self.a)
  } else if i + 1 == n {
    Known(self.b)
  } else {
    match self.given {
      Some(g) => Known(at(g, i - 1))
      None => Unknown(self.index + i - 1)
    }
  }
}

///|
fn Form::speed(self : Form, f : Double) -> Double raise SurfacesError {
  fmax(self.along(f).1.len(), 1.0e-12)
}

///|
/// The basis of a curve on `c`'s knots and weights at `t`: the point it weighs, and its value and first two
/// derivatives (`rational_basis`).
fn rational_basis(
  c : Form,
  t : Double,
) -> Array[(Int32, Array[Double])] raise SurfacesError {
  let degree = c.degree()
  let count = c.points.length()
  let (lo, hi) = (at(c.knots, degree), at(c.knots, count))
  guard @nurbs.basis_derivatives(
      c.knots,
      degree,
      count,
      fmin(fmax(t, lo), hi),
      2,
    )
    is Some((first, n)) else {
    raise Broken("a far curve's basis")
  }
  let out = []
  let weight = (k : Int32) => {
    let mut s = 0.0
    for j in 0..<=degree {
      s += at(at(n, j), k) * at(c.points, first + j).w
    }
    s
  }
  let (w0, w1, w2) = (weight(0), weight(1), weight(2))
  guard w0.abs() > 1.0e-300 else { raise Broken("a far curve's basis") }
  for j in 0..<=degree {
    let w = at(c.points, first + j).w
    let r = at(at(n, j), 0) * w / w0
    let r1 = (at(at(n, j), 1) * w - r * w1) / w0
    let r2 = (at(at(n, j), 2) * w - 2.0 * r1 * w1 - r * w2) / w0
    out.push((first + j, [r, r1, r2]))
  }
  out
}

///|
/// A least-squares system over `m` unknown points, by its normal equations.
priv struct FarSystem {
  m : Int32
  a : Array[Double]
  b : Array[@values.Vec3]
}

///|
/// The row "the sum of the terms is `target`", its square weighed by `w`.
fn FarSystem::row(
  self : FarSystem,
  terms : Array[(FarSlot, Double)],
  target : @values.Vec3,
  w : Double,
) -> Unit {
  let mut rhs = target
  let unknown = []
  for t in terms {
    match t.0 {
      Unknown(i) => unknown.push((i, t.1))
      Known(p) => rhs = rhs - p.scale(t.1)
    }
  }
  for i in unknown {
    for j in unknown {
      self.a[i.0 * self.m + j.0] += w * i.1 * j.1
    }
    self.b[i.0] = self.b[i.0] + rhs.scale(w * i.1)
  }
}

///|
/// The unknowns, by elimination with row exchanges.
fn FarSystem::solve(
  self : FarSystem,
) -> Array[@values.Vec3] raise SurfacesError {
  let { m, a, b, } = self
  for c in 0..<m {
    let mut pivot = c
    for r in (c + 1)..<m {
      if a[r * m + c].abs() >= a[pivot * m + c].abs() {
        pivot = r
      }
    }
    guard a[pivot * m + c].abs() > 1.0e-300 else {
      raise NotCovered("the far curve's system is singular")
    }
    if pivot != c {
      for k in 0..<m {
        a.swap(c * m + k, pivot * m + k)
      }
      b.swap(c, pivot)
    }
    let d = a[c * m + c]
    for r in (c + 1)..<m {
      let f = a[r * m + c] / d
      if f != 0.0 {
        for k in c..<m {
          a[r * m + k] -= f * a[c * m + k]
        }
        b[r] = b[r] - b[c].scale(f)
      }
    }
  }
  let x = Array::make(m, v3(0.0, 0.0, 0.0))
  for r in m>..0 {
    let mut s = b[r]
    for k in (r + 1)..<m {
      s = s - x[k].scale(a[r * m + k])
    }
    x[r] = s.scale(1.0 / a[r * m + r])
    guard is_whole(x[r]) else {
      raise NotCovered("the far curve's system is singular")
    }
  }
  x
}

///|
/// The far curves of the strips whose rulings turn freely, solved together along the chain (`far_curves`): each on
/// its edge's knots and weights, near the rulings' ends, fair, leaving along its chord, and going on in slope and
/// curvature where the chain runs on smoothly.
fn far_curves(
  fars : Array[Far?],
  exact : Array[Form?],
  smooth : Array[Bool],
) -> Array[Form?] raise SurfacesError {
  let mut m = 0
  for f in fars {
    if f is Some(f) && f.given is None {
      m += Int32::max(f.rulings.base.points.length() - 2, 0)
    }
  }
  if m > MAX_FREE {
    raise Refused(
      "a ruled surface's free far curves have more than \{MAX_FREE} control points",
    )
  }
  let sys : FarSystem = {
    m,
    a: Array::make(m * m, 0.0),
    b: Array::make(m, v3(0.0, 0.0, 0.0)),
  }
  let zero = v3(0.0, 0.0, 0.0)
  for far in fars {
    guard far is Some(far) else { continue }
    let c = far.rulings.base
    let degree = c.degree()
    let count = c.points.length()
    let mut length = 0.0
    for k in 0..<32 {
      length += c.along(k.to_double() / 32.0).0.dist(
        c.along((k + 1).to_double() / 32.0).0,
      )
    }
    let length = fmax(length, 1.0e-12)
    let terms = (t : Double, k : Int32, scale : Double) => {
      let out = []
      for x in rational_basis(c, t) {
        out.push((far.slot(x.0), x.1[k] * scale))
      }
      out
    }
    let (t0, t1) = (at(c.knots, degree), at(c.knots, count))
    for i in 0..<count {
      let mut g = 0.0
      for k in (i + 1)..<=(i + degree) {
        g += at(c.knots, k)
      }
      let g = g / degree.to_double()
      let f = fmin(fmax((g - t0) / (t1 - t0), 0.0), 1.0)
      sys.row(terms(g, 0, 1.0), far.rulings.end_at(f), W_CLOSE)
    }
    for i in 1..<c.knots.length() {
      let (a, z) = (at(c.knots, i - 1), at(c.knots, i))
      if !(z > a && a >= t0 && z <= t1) {
        continue
      }
      for q in 0..<FAIR_PER_SPAN {
        let t = a + (z - a) * (q.to_double() + 0.5) / FAIR_PER_SPAN.to_double()
        let s = c.speed((t - t0) / (t1 - t0))
        let w = W_FAIR *
          (length * length * length) *
          s *
          (z - a) /
          FAIR_PER_SPAN.to_double()
        sys.row(terms(t, 2, 1.0 / (s * s)), zero, w)
      }
    }
    let chord = far.b - far.a
    if chord.len() > 1.0e-12 {
      let way = chord.scale(1.0 / chord.len())
      let reach = chord.len() / length
      let w = W_TANGENT * length * length
      sys.row(terms(t0, 1, 1.0), way.scale(c.speed(0.0) * reach), w)
      sys.row(terms(t1, 1, 1.0), way.scale(c.speed(1.0) * reach), w)
    }
  }
  let n = fars.length()
  for k in 0..<n {
    let next = (k + 1) % n
    if !at(smooth, k) || (fars[k] is None && fars[next] is None) {
      continue
    }
    for order in 1..<=2 {
      let row = []
      let mut target = zero
      // one side at its end, the other at its start
      for side in [(k, 1.0, 1.0), (next, 0.0, -1.0)] {
        let (i, f, sign) = side
        let power = (s : Double) => if order == 1 { s } else { s * s }
        let end_of = (c : Form) => {
          if f == 1.0 {
            at(c.knots, c.points.length())
          } else {
            at(c.knots, c.degree())
          }
        }
        match (fars[i], at(exact, i)) {
          (Some(far), _) => {
            let c = far.rulings.base
            let scale = sign / power(c.speed(f))
            for x in rational_basis(c, end_of(c)) {
              row.push((far.slot(x.0), x.1[order] * scale))
            }
          }
          (None, Some(top)) => {
            let mut known = zero
            for x in rational_basis(top, end_of(top)) {
              known = known + plain(at(top.points, x.0)).scale(x.1[order])
            }
            target = target - known.scale(sign / power(top.speed(f)))
          }
          (None, None) => ()
        }
      }
      sys.row(row, target, W_JOIN)
    }
  }
  let x = if m == 0 { [] } else { sys.solve() }
  let out : Array[Form?] = []
  for far in fars {
    match far {
      None => out.push(None)
      Some(far) => {
        let c = far.rulings.base
        let points = []
        for i, h in c.points {
          let p = match far.slot(i) {
            Unknown(j) => at(x, j)
            Known(p) => p
          }
          points.push(hp(p, h.w))
        }
        out.push(Some({ knots: c.knots, points, }))
      }
    }
  }
  out
}
