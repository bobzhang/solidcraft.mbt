// Dogbone reliefs: the bite of a round bit cut into inside corners, so that a square part seats
// in them. Ported from `crates/feature-fabrication/src/dogbone.rs` (where each cylinder goes),
// `ops/dogbone.rs` beside it (which edges are corners) and `crates/doc/src/dogbone.rs`.

///|
/// Which wall the bite of a T-bone goes into.
priv enum BoneSide {
  Longer
  Shorter
}

///|
/// Where the circle goes in its corner.
priv enum BoneStyle {
  /// On the bisector, so far short of the corner.
  Bisector(Double)
  TBone(BoneSide)
}

///|
priv struct BoneOptions {
  radius : Double
  style : BoneStyle
  max_angle : Double
}

///|
/// Why an edge or a face gets no relief.
priv enum BoneSkip {
  Convex
  Flat
  TooOpen(Double)
  Unreached
  Overhang
  TooLong
  NotStraight
  NotTwoFaces
  NotPlanar
  NotAlong
  NoCorners
}

///|
priv struct BoneSkipped {
  edge : Int32?
  face : Int32?
  at : @values.Vec3
  why : BoneSkip
}

///|
/// A relief's cylinder.
priv struct Bore {
  base : @values.Vec3
  axis : @values.Vec3
  radius : Double
  height : Double
}

///|
/// One wall of a corner: its outward normal, whether it lies left of the edge seen from
/// outside, and its other straight edges that meet the edge.
priv struct BoneWall {
  outward : @values.Vec3
  left : Bool
  length : Double
}

///|
/// Directions this near in line make no corner.
const BONE_STRAIGHT : Double = 1.0e-9

///|
/// The largest size accepted (mm).
const BONE_SIZE : Double = 1.0e6

///|
fn[T] bone_invalid(why : String) -> T raise Failure {
  raise Kernel("dogbone: invalid input: \{why}")
}

///|
fn bone_unit(v : @values.Vec3) -> @values.Vec3 raise Failure {
  match v.normalized() {
    Some(n) => n
    None => bone_invalid("a vector of zero length")
  }
}

///|
/// The angle between two directions, by the cross product where the cosine loses digits.
fn wedge_angle(a : @values.Vec3, b : @values.Vec3) -> Double {
  let (aa, bb) = (a.dot(a), b.dot(b))
  let dot = a.dot(b)
  let squared = dot * dot / aa / bb
  let cos = if dot < 0.0 { -squared.sqrt() } else { squared.sqrt() }
  if squared < 0.81 {
    @det.acos(cos)
  } else {
    let cross = a.cross(b)
    let sine = (cross.dot(cross) / aa / bb).sqrt()
    if cos < 0.0 {
      HALF_TURN - @det.asin(sine)
    } else {
      @det.asin(sine)
    }
  }
}

///|
/// The stretch of the wall leaving a corner along unit `d` that is inside the circle about
/// `centre`, `None` where the circle misses it (`wall_chord`).
fn wall_chord(
  centre : @values.Vec3,
  d : @values.Vec3,
  r : Double,
) -> (Double, Double)? {
  let h = centre.dot(d)
  let p = (centre - d.scale(h)).len()
  let root = if (p - r).abs() <= 8.881784197001252e-16 * r {
    0.0
  } else if p < r {
    ((r - p) * (r + p)).sqrt()
  } else {
    return None
  }
  let far = h + root
  if far < 0.0 {
    None
  } else {
    Some((fmax(h - root, 0.0), far))
  }
}

///|
/// Whether the circle cuts into the wall, and not only touches it.
fn bites(centre : @values.Vec3, d : @values.Vec3, r : Double) -> Bool {
  wall_chord(centre, d, r) is Some((near, far)) &&
  far - near > (8.0 * r * 1.0e-12).sqrt()
}

///|
/// The centre of the circle from the corner whose walls leave it along `a` and `b`, or why
/// there is none (`wedge_relief`).
fn BoneOptions::centre(
  self : BoneOptions,
  a : @values.Vec3,
  b : @values.Vec3,
  axis : @values.Vec3,
  la : Double,
  lb : Double,
) -> Result[@values.Vec3, BoneSkip] raise Failure {
  let angle = wedge_angle(a, b)
  // A hundredth of a degree more is how it was drawn, not another shape.
  if angle > self.max_angle + 0.01 * HALF_TURN / 180.0 {
    return Err(TooOpen(angle))
  }
  let r = self.radius
  let centre = match self.style {
    Bisector(gap) => bone_unit(a + b).scale(r + gap)
    TBone(side) => {
      // Of two walls as long, the one from which the void turns counter-clockwise.
      let longer_is_a = if (la - lb).abs() <= 1.0e-9 * fmax(la, lb) {
        let mut big = axis.x
        for v in [axis.y, axis.z] {
          if v.abs() > big.abs() {
            big = v
          }
        }
        let up = if big < 0.0 { -axis } else { axis }
        a.cross(b).dot(up) > 0.0
      } else {
        la > lb
      }
      let a_first = match side {
        Longer => longer_is_a
        Shorter => !longer_is_a
      }
      (if a_first { a } else { b }).scale(r)
    }
  }
  if !bites(centre, a, r) && !bites(centre, b, r) {
    return Err(Unreached)
  }
  Ok(centre)
}

///|
/// How steep a face at the end `here` of an edge is, `None` where it faces back along the
/// edge, as a pocket's floor does (`end_slope`).
fn end_slope(
  there : @values.Vec3,
  here : @values.Vec3,
  outward : @values.Vec3,
) -> Double? raise Failure {
  let d = bone_unit(here - there)
  let n = bone_unit(outward)
  let rise = d.dot(n)
  if rise <= BONE_STRAIGHT {
    None
  } else {
    Some((n - d.scale(rise)).len() / rise)
  }
}

///|
/// How far a relief runs on past an open end (`extension`).
fn past_end(
  there : @values.Vec3,
  here : @values.Vec3,
  faces : Array[@values.Vec3?],
  radius : Double,
  reach : Double,
) -> Double raise Failure {
  let mut steepest : Double? = None
  for outward in faces {
    guard outward is Some(outward) &&
      end_slope(there, here, outward) is Some(slope) else {
      return 0.0
    }
    steepest = Some(
      match steepest {
        Some(s) => fmax(s, slope)
        None => slope
      },
    )
  }
  match steepest {
    Some(slope) => radius + reach * slope
    None => 0.0
  }
}

///|
/// How far a relief stops short of a blind end whose faces lean over the corner (`pull_back`).
fn short_of_end(
  there : @values.Vec3,
  here : @values.Vec3,
  faces : Array[@values.Vec3?],
  centre : @values.Vec3,
  radius : Double,
) -> Double raise Failure {
  let mut back = 0.0
  for outward in faces {
    guard outward is Some(outward) else { continue }
    if end_slope(there, here, outward) is Some(_) {
      continue
    }
    let d = bone_unit(here - there)
    let n = bone_unit(outward)
    let rise = d.dot(n)
    if rise.abs() <= BONE_STRAIGHT {
      continue
    }
    let tilt = n - d.scale(rise)
    let lift = radius * tilt.len() - tilt.dot(centre)
    back = fmax(back, fmax(lift, 0.0) / rise.abs())
  }
  back
}

///|
/// The relief of the straight edge from `start` to `end` between two walls, or why none
/// (`edge_relief`). `ends` are the outward normals of the other faces at each end.
fn BoneOptions::relief(
  self : BoneOptions,
  start : @values.Vec3,
  end : @values.Vec3,
  walls : (BoneWall, BoneWall),
  ends : (Array[@values.Vec3?], Array[@values.Vec3?]),
) -> Result[Bore, BoneSkip] raise Failure {
  let axis = bone_unit(end - start)
  let into = (w : BoneWall) => {
    let side = bone_unit(w.outward).cross(axis)
    bone_unit(if w.left { side } else { -side })
  }
  let (wa, wb) = (into(walls.0), into(walls.1))
  let side = wa.dot(bone_unit(walls.1.outward))
  if side.abs() <= BONE_STRAIGHT {
    return Err(Flat)
  }
  if side < 0.0 {
    return Err(Convex)
  }
  let reach = self.radius +
    (match self.style {
      Bisector(gap) => self.radius + gap
      TBone(_) => self.radius
    })
  let before = past_end(end, start, ends.0, self.radius, reach)
  let after = past_end(start, end, ends.1, self.radius, reach)
  if before > BONE_SIZE || after > BONE_SIZE {
    return Err(TooLong)
  }
  let centre = match self.centre(wa, wb, axis, walls.0.length, walls.1.length) {
    Ok(centre) => centre
    Err(why) => return Err(why)
  }
  let first = if before > 0.0 {
    0.0
  } else {
    short_of_end(end, start, ends.0, centre, self.radius)
  }
  let last = if after > 0.0 {
    0.0
  } else {
    short_of_end(start, end, ends.1, centre, self.radius)
  }
  let height = (end - start).len() + before + after - first - last
  if height <= 1.0e-5 {
    return Err(Overhang)
  }
  Ok({
    base: start + centre - axis.scale(before) + axis.scale(first),
    axis,
    radius: self.radius,
    height,
  })
}

///|
/// How each face of a body faces, and the edges around it.
priv struct BoneBody {
  brep : @brep.Brep
  outward : Array[@values.Vec3?]
  forward : Array[Bool?]
}

///|
fn BoneBody::of(brep : @brep.Brep) -> BoneBody {
  let forward : Array[Bool?] = Array::make(brep.faces.length(), None)
  let twice = Set([])
  for shell in brep.shells {
    guard shell is Faces(faces~, ..) else { continue }
    for use_ in faces {
      if forward.get(use_.face) is Some(found) {
        if found is Some(_) {
          twice.insert(use_.face)
        }
        forward[use_.face] = Some(use_.forward)
      }
    }
  }
  for i in twice {
    forward[i] = None
  }
  // `forward` tells of the surface a face's outlines are drawn on, which may be a net that
  // faces the other way.
  for i, face in brep.faces {
    if net_faces_back(face) {
      forward[i] = forward[i].map(f => !f)
    }
  }
  let outward = brep.faces.mapi((i, face) => {
    guard face.surface is (Plane(..) | PlaneThrough(..)) &&
      flat_side(face.surface) is Some((_, n)) &&
      forward[i] is Some(along) &&
      n.normalized() is Some(n) else {
      return None
    }
    Some(if along { n } else { -n })
  })
  { brep, outward, forward, }
}

///|
/// Whether the net a flat, round or pointed face is drawn on faces against its surface.
fn net_faces_back(face : @brep.Face) -> Bool {
  let net = match face.nurbs {
    Some(Spline(points~, ..)) => points
    Some(RationalSpline(homogeneous~, ..)) =>
      homogeneous.map(row => {
        row.map(h => @values.vec3(h.x, h.y, h.z).scale(1.0 / h.w))
      })
    _ => return false
  }
  let normal = (p : @values.Vec3) => {
    match analytic_of(face.surface) {
      Some(Flat(_, n)) => Some(n)
      Some(Round(o, axis, _)) => {
        let q = p - o
        Some(q - axis.scale(q.dot(axis)))
      }
      // A cone's surface may be beyond its apex, where its natural normal is turned too.
      Some(Pointed(apex, axis, _)) => {
        let q = p - apex
        Some(q - axis.scale(q.dot(axis)))
      }
      _ => None
    }
  }
  let rows = net.length()
  guard rows >= 2 && net[0].length() >= 2 else { return false }
  let cols = net[0].length()
  let mut most = 0.0
  for corner in [(0, 0), (rows - 1, 0), (0, cols - 1), (rows - 1, cols - 1)] {
    let (i, j) = corner
    guard net.get(i) is Some(row) && row.get(j) is Some(p) else { continue }
    let (i2, si) = if i == 0 { (1, 1.0) } else { (i - 1, -1.0) }
    let (j2, sj) = if j == 0 { (1, 1.0) } else { (j - 1, -1.0) }
    guard net[i2].get(j) is Some(a) &&
      row.get(j2) is Some(b) &&
      normal(p) is Some(n) else {
      continue
    }
    let along = (a - p).cross(b - p).dot(n) * si * sj
    if along.abs() > most.abs() {
      most = along
    }
  }
  most < 0.0
}

///|
fn BoneBody::ends(
  self : BoneBody,
  edge : Int32,
) -> (@values.Vec3, @values.Vec3) {
  let (a, b) = self.brep.edges[edge].vertices
  (self.brep.vertices[a].point, self.brep.vertices[b].point)
}

///|
fn BoneBody::middle(self : BoneBody, edge : Int32) -> @values.Vec3 {
  let (a, b) = self.ends(edge)
  (a + b).scale(0.5)
}

///|
/// The uses of its edges by a face.
fn BoneBody::uses(self : BoneBody, face : Int32) -> Array[(Int32, Bool)] {
  let out = []
  for l in self.brep.faces[face].loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      out.push((u.edge, u.forward))
    }
  }
  out
}

///|
fn BoneBody::wall(self : BoneBody, face : Int32, edge : Int32) -> BoneWall? {
  guard self.outward[face] is Some(outward) && self.forward[face] is Some(along) else {
    return None
  }
  let uses = self.uses(face)
  guard uses.filter(u => u.0 == edge) is [(_, forward)] else { return None }
  let (a, b) = self.brep.edges[edge].vertices
  let mut length = 0.0
  for u in uses {
    let other = self.brep.edges[u.0]
    let (c, d) = other.vertices
    if u.0 != edge &&
      other.curve is Line(..) &&
      (c == a || c == b || d == a || d == b) {
      let (p, q) = self.ends(u.0)
      length = fmax(length, (q - p).len())
    }
  }
  Some({ outward, left: forward == along, length, })
}

///|
/// The outward normals of the faces at a vertex other than the walls.
fn BoneBody::faces_at(
  self : BoneBody,
  vertex : Int32,
  walls : Array[Int32],
) -> Array[@values.Vec3?] {
  let out = []
  for i in 0..<self.brep.faces.length() {
    if walls.contains(i) {
      continue
    }
    let touches = self.brep.faces[i].loops.any(l => {
      match l {
        Edges(edges~) =>
          edges.any(u => {
            let (a, b) = self.brep.edges[u.edge].vertices
            a == vertex || b == vertex
          })
        Vertex(vertex=v) => v == vertex
      }
    })
    if touches {
      out.push(self.outward[i])
    }
  }
  out
}

///|
/// How far an edge leans from a direction, either way.
fn BoneBody::lean(
  self : BoneBody,
  edge : Int32,
  axis : @values.Vec3,
) -> Double raise Failure {
  let (a, b) = self.ends(edge)
  let off = wedge_angle(bone_unit(b - a), bone_unit(axis))
  fmin(off, HALF_TURN - off)
}

///|
/// The relief of one edge, or why none (`relieve`).
fn BoneBody::relieve(
  self : BoneBody,
  edge : Int32,
  along : @values.Vec3?,
  options : BoneOptions,
) -> Result[Bore, BoneSkip] raise Failure {
  let record = self.brep.edges[edge]
  if !(record.curve is Line(..)) {
    return Err(NotStraight)
  }
  if along is Some(axis) && self.lean(edge, axis) > 1.0e-6 {
    return Err(NotAlong)
  }
  guard record.uses.length() == 2 && used_faces(record) is [first, second] else {
    return Err(NotTwoFaces)
  }
  guard (self.wall(first, edge), self.wall(second, edge)) is (Some(a), Some(b)) else {
    return Err(NotPlanar)
  }
  let (start, end) = self.ends(edge)
  let (v0, v1) = record.vertices
  options.relief(
    start,
    end,
    (a, b),
    (self.faces_at(v0, [first, second]), self.faces_at(v1, [first, second])),
  )
}

///|
/// The straight edges off a face that leave it square, from its corners (`face_corners`).
fn BoneBody::corners(
  self : BoneBody,
  face : Int32,
  axis : @values.Vec3,
) -> Array[Int32] raise Failure {
  let own = self.uses(face).map(u => u.0)
  let vertices = Set([])
  for e in own {
    let (a, b) = self.brep.edges[e].vertices
    vertices.insert(a)
    vertices.insert(b)
  }
  let out = []
  for i, e in self.brep.edges {
    if !own.contains(i) &&
      (vertices.contains(e.vertices.0) || vertices.contains(e.vertices.1)) &&
      e.curve is Line(..) &&
      self.lean(i, axis) <= 1.0e-6 {
      out.push(i)
    }
  }
  out
}

///|
/// Where a face is named by: its first vertex.
fn BoneBody::face_point(self : BoneBody, face : Int32) -> @values.Vec3 {
  match self.uses(face) {
    [(edge, _), ..] => self.ends(edge).0
    [] => @values.vec3_zero
  }
}

///|
/// The cylinders to cut at the edges and at the corners of the faces, and what was skipped
/// (`plan_read`).
fn BoneBody::plan(
  self : BoneBody,
  edges : Array[Int32],
  faces : Array[Int32],
  along : @values.Vec3?,
  options : BoneOptions,
) -> (Array[Bore], Array[BoneSkipped]) raise Failure {
  let bores = []
  let skipped = []
  let seen = Set([])
  // Off the bit's axis, unless a face takes them as its corners.
  let off = Set([])
  let relieve = (e : Int32, along : @values.Vec3?) => {
    let result = self.relieve(e, along, options)
    match result {
      Ok(bore) => bores.push(bore)
      Err(why) =>
        skipped.push(
          ({ edge: Some(e), face: None, at: self.middle(e), why, } : BoneSkipped),
        )
    }
    result is Err(NotAlong)
  }
  for e in edges {
    if seen.contains(e) || off.contains(e) {
      continue
    }
    if relieve(e, along) {
      off.insert(e)
    } else {
      seen.insert(e)
    }
  }
  for f in faces {
    let skip = (why : BoneSkip) => {
      skipped.push({ edge: None, face: Some(f), at: self.face_point(f), why, })
    }
    guard self.outward[f] is Some(axis) else {
      skip(NotPlanar)
      continue
    }
    let corners = self.corners(f, axis)
    if corners.is_empty() {
      skip(NoCorners)
    }
    for e in corners {
      if !seen.contains(e) {
        seen.insert(e)
        relieve(e, Some(axis)) |> ignore
      }
    }
  }
  (
    bores,
    skipped.filter(s => {
      !(s.why is NotAlong && s.edge is Some(e) && seen.contains(e))
    }),
  )
}

///|
fn BoneSkip::text(self : BoneSkip, largest : Double) -> String {
  match self {
    Convex => "convex"
    Flat => "flat"
    TooOpen(angle) =>
      "too open (corner angle \{shown_degrees(angle)}, largest angle \{shown_degrees(largest)})"
    Unreached => "gap too large"
    Overhang => "overhang"
    TooLong => "too long"
    NotStraight => "not straight"
    NotTwoFaces => "not between two faces"
    NotPlanar => "not planar"
    NotAlong => "not along axis"
    NoCorners => "no corners"
  }
}

///|
/// An angle in degrees to four places, without trailing zeros.
fn shown_degrees(angle : Double) -> String {
  let d = angle * 180.0 / HALF_TURN
  if d > 0.0 && d < 0.00005 {
    return "<0.0001°"
  }
  let units = (d * 10000.0).round().to_int64()
  let whole = units / 10000L
  let rest = (units % 10000L).to_string().pad_start(4, '0')
  let rest = rest.trim_end(chars="0")
  if rest.is_empty() {
    "\{whole}°"
  } else {
    "\{whole}.\{rest}°"
  }
}

///|
/// What a step says of the edges it skipped (`skipped_note`).
fn skipped_note(skipped : Array[BoneSkipped], largest : Double) -> String {
  let named = []
  for s in skipped {
    if named.length() == 6 {
      break
    }
    named.push(
      "[\{fixed3(s.at.x)}, \{fixed3(s.at.y)}, \{fixed3(s.at.z)}] \{s.why.text(largest)}",
    )
  }
  let more = skipped.length() - named.length()
  let tail = if more > 0 { " and \{more} more" } else { "" }
  let s = if skipped.length() == 1 { "" } else { "s" }
  "skipped \{skipped.length()} edge\{s}: \{named.join(", ")}\{tail}"
}

///|
fn Run::dogbone_step(self : Run, f : Feature) -> Unit raise Failure {
  let d = self.length_of(f, "diameter")
  if !(d > 0.0 && d <= 100_000.0) {
    raise Invalid("the bit diameter must be more than 0 and at most 100000 mm")
  }
  let style = match f.text("style", "normal") {
    "normal" => Bisector(0.0)
    "minimal" => {
      let gap = if field(f.fields, "gap") is Some(_) {
        self.length_of(f, "gap")
      } else {
        d * 0.05
      }
      if !(gap >= 0.0 && gap <= 100_000.0) {
        raise Invalid("the gap must be at least 0 and at most 100000 mm")
      }
      Bisector(gap)
    }
    "t_bone" =>
      TBone(
        match f.text("side", "longer") {
          "longer" => Longer
          "shorter" => Shorter
          _ => raise Invalid("damaged design: `side` is not a dogbone's side")
        },
      )
    _ => raise Invalid("damaged design: `style` is not a dogbone's style")
  }
  let largest = if field(f.fields, "max_angle") is Some(_) {
    self.value_of(f.fields, "max_angle", Angle)
  } else {
    HALF_TURN / 2.0
  }
  if !(largest > 0.0 && largest <= HALF_TURN) {
    raise Invalid("the largest corner angle must be between 0° and 180°")
  }
  let along = if field(f.fields, "along") is Some(_) {
    Some(vector_in(f.fields, "along"))
  } else {
    None
  }
  let points = points_of(f, "edges")
  let on_faces = points_of(f, "faces")
  if points.is_empty() && on_faces.is_empty() {
    raise Invalid(
      "pick the inside corner edges, or the faces whose inside corners to relieve",
    )
  }
  let mut at : Int32? = None
  let faces = if on_faces.is_empty() {
    []
  } else {
    let picked = self.picked_faces(
      f,
      "Dogbone",
      owner_of(f),
      on_faces,
      f.names("face_names"),
    )
    at = Some(picked.body)
    picked.faces
  }
  let edges = []
  let notes = []
  if !points.is_empty() {
    let refs = []
    for json in list_in(f.fields, "edge_refs") {
      guard edge_ref(json) is Some(r) else {
        raise Invalid("damaged design: `edge_refs` is not whole")
      }
      refs.push(r)
    }
    let picks : @dress.EdgePicks = {
      points,
      refs,
      names: f.names("edge_names"),
    }
    let (bodies, _) = self.blend_bodies(f, picks)
    let body = at.unwrap_or(bodies[0])
    if bodies.any(b => b != body) {
      raise NotCovered("corners on more than one body")
    }
    at = Some(body)
    guard EdgeTable::of(self.bodies[body].shape) is Some(table) else {
      raise NotCovered("`\{self.bodies[body].name}`, which this step works on,")
    }
    let now = if picks.names.all(n => n == "") {
      points
    } else {
      let (now, said) = self.named_edges(f, picks, table)
      notes.append(said)
      now
    }
    for p in now {
      let far = Array::makei(table.brep.edges.length(), e => {
        table.distance(e, p)
      })
      let mut best = 0
      for e, d in far {
        if d < far[best] {
          best = e
        }
      }
      for e, d in far {
        if e != best && d - far[best] <= 1.0e-6 {
          raise NotCovered("an edge picked at its end")
        }
      }
      edges.push(best)
    }
  }
  guard at is Some(at) && self.bodies[at].shape.brep is Some(brep) else {
    raise NotCovered("the body this step works on")
  }
  let body = self.bodies[at]
  let (bores, skipped) = BoneBody::of(brep).plan(edges, faces, along, {
    radius: d / 2.0,
    style,
    max_angle: largest,
  })
  let warned = skipped.filter(s => {
    s.face is Some(_) || (s.edge is Some(e) && edges.contains(e))
  })
  if !warned.is_empty() {
    notes.push(skipped_note(warned, largest))
  }
  if bores.is_empty() {
    if warned.length() < skipped.length() {
      notes.push(skipped_note(skipped, largest))
    }
    let why = if notes.is_empty() { "" } else { " (\{notes.join("; ")})" }
    raise Invalid("no inside corner to relieve\{why}")
  }
  self.notes.append(notes)
  let tools = bores.map(b => {
    primitive_tool(Cylinder(b.base, b.axis, b.radius, b.height))
  })
  let key = bores
    .map(b => {
      "\{vec_key(b.base)},\{vec_key(b.axis)},\{bits(b.radius)},\{bits(b.height)}"
    })
    .join(";")
  self.apply(f, "dogbone|\{f.id}|\{key}", tools, "cut", [body.name])
}
