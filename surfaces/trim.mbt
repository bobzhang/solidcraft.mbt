// Trimming: `trim_keep`, `trim_sheet_keep`, `mutual_trim`, `meet`, `face_meet` of
// crates/kernel-solidcore/src/surface_trim.rs, with their checks and messages.

///|
/// What cuts a surface.
pub(all) enum TrimTool {
  /// A whole plane.
  Plane(@values.Plane)
  /// The surface of one face of a body, carried on past the face's edges.
  Face(@brep.Brep, Int32)
  /// A whole sheet as it is, ending where it ends.
  Sheet(@brep.Brep)
  /// Chains of curves drawn on a plane, swept both ways along a direction (the plane's normal
  /// when none), an open chain running straight on past its ends.
  Curves(@values.Plane, Array[Array[@values.Seg2]], @values.Vec3?)
}

///|
/// What a trim keeps.
pub(all) enum Keep {
  /// What lies on the side of the tool this point is on (for a sheet: the region it picks).
  Side(@values.Vec3)
  /// The connected regions nearest these points.
  Regions(Array[@values.Vec3])
}

///|
const MAX_PICKS : Int32 = 10_000

///|
fn Keep::points(self : Keep) -> Array[@values.Vec3] {
  match self {
    Side(p) => [p]
    Regions(ps) => ps
  }
}

///|
fn Keep::check(self : Keep) -> Unit raise SurfacesError {
  let at = self.points()
  if at.is_empty() {
    raise Refused("pick what to keep")
  }
  if at.length() > MAX_PICKS {
    raise Refused("too many points to keep")
  }
  if !at.iter().all(p => p.is_finite()) {
    raise Refused("a point to keep is not finite")
  }
}

///|
/// The net of a body, its faces the operand's own.
fn Net::of(body : @brep.Brep, operand : Int32) -> Net raise SurfacesError {
  let net = Net::new(0.0)
  net.add(body, i => Some(same_face(operand, i, Kept))) |> ignore
  net
}

///|
/// How near two bodies lie to meet: the coarser of their tolerances.
fn meeting_tol(a : @brep.Brep, b : @brep.Brep) -> Double {
  let mut tol = fmax(a.tolerance, b.tolerance)
  for x in [a, b] {
    for e in x.edges {
      tol = fmax(tol, e.tolerance)
    }
  }
  tol
}

///|
/// The size of a body: its bounds' diagonal, by its edges.
fn Net::size(self : Net) -> Double raise SurfacesError {
  let inf = @double.infinity
  let mut lo = v3(inf, inf, inf)
  let mut hi = -lo
  for e in self.edges {
    for s in e.samples(16) {
      let p = s.1
      lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
  }
  (hi - lo).len()
}

///|
fn face_tool(body : @brep.Brep, face : Int32) -> ToolFace raise SurfacesError {
  let net = Net::of(body, 1)
  let f = match net.faces.get(face) {
    Some(f) => f
    None => raise Refused("no such face")
  }
  let chart = f.chart()
  { support: chart.support(), chart, bound: None, }
}

///|
fn sheet_tools(body : @brep.Brep) -> Array[ToolFace] raise SurfacesError {
  let net = Net::of(body, 1)
  net.faces.mapi((i, f) => {
    let chart = f.chart()
    { support: chart.support(), chart, bound: Some((net, i)), }
  })
}

///|
/// The regions the faces form, joined over the edges two share where the cut doesn't run.
fn Net::regions(
  self : Net,
  seams : Map[Int32, Bool],
) -> Array[Int32] raise SurfacesError {
  let first : Map[Int32, Int32] = Map([])
  let of = Array::makei(self.faces.length(), i => i)
  for i, f in self.faces {
    for l in f.loops {
      for u in l {
        if seams.contains(u.edge) {
          continue
        }
        match first.get(u.edge) {
          None => first[u.edge] = i
          Some(j) => {
            let a = at(of, i)
            let b = at(of, j)
            if a != b {
              for k, x in of {
                if x == b {
                  of[k] = a
                }
              }
            }
          }
        }
      }
    }
  }
  of
}

///|
/// The faces `keep` says, of a net a tool has cut.
fn Net::kept(
  self : Net,
  parted : Parted,
  side : Support?,
  keep : Keep,
) -> Array[Bool] raise SurfacesError {
  match (side, keep) {
    (Some(tool), Side(p)) => {
      tool.sure(p)
      for f in self.faces {
        tool.sure(self.inner_point(f))
      }
      let want = tool.field(p) >= 0.0
      self.faces.map(f => (tool.field(self.inner_point(f)) >= 0.0) == want)
    }
    _ => {
      let of = self.regions(parted.seams)
      let wanted : Map[Int32, Bool] = Map([])
      for p in keep.points() {
        let gaps = self.faces.map(f => self.distance_to(f, p))
        let mut best = 0
        for i, d in gaps {
          if d < at(gaps, best) {
            best = i
          }
        }
        let least = at(gaps, best)
        let touch = self.size() * 1.0e-6 + 1.0e-9
        for i, d in gaps {
          if at(of, i) != at(of, best) && d - least <= touch {
            raise Refused(PICK_ON_THE_CUT)
          }
        }
        wanted[at(of, best)] = true
      }
      of.map(r => wanted.contains(r))
    }
  }
}

///|
const PICK_ON_THE_CUT : String = "a point to keep is on the cut between regions: pick a point inside the part to keep"

///|
/// Takes away the faces not kept.
fn Net::take(
  self : Net,
  parted : Parted,
  kept : Array[Bool],
) -> Unit raise SurfacesError {
  if !kept.contains(true) {
    raise Refused("nothing is left on that side of the tool")
  }
  let pieces : Map[Int32, Int32] = Map([])
  for i, k in kept {
    if k {
      let s = at(parted.source, i)
      pieces[s] = pieces.get_or_default(s, 0) + 1
    }
  }
  let faces = []
  for i, f in self.faces {
    if !at(kept, i) {
      continue
    }
    let s = at(parted.source, i)
    let whole = parted.source.iter().filter(x => x == s).count() == 1
    let change : @brep.Change = if whole {
      f.from.change
    } else if pieces.get(s) == Some(1) {
      Modified
    } else {
      Split
    }
    faces.push({ ..f, from: { ..f.from, change, }, })
  }
  self.faces.clear()
  for f in faces {
    self.faces.push(f)
  }
}

///|
/// A slanted plane cuts a round wall all the way round in one closed curve, which the wall's seam
/// parts where it crosses it; the original's ellipse is parted where it starts too: at its highest
/// point along the axis of a cylinder or cone, at the lowest of a sphere's circle.
fn Net::part_ellipses(self : Net, parted : Parted) -> Unit raise SurfacesError {
  let count = self.uses()
  for e in 0..<self.edges.length() {
    let edge = at(self.edges, e)
    if !parted.seams.contains(e) ||
      at(count, e) != 1 ||
      edge.ends.0 != edge.ends.1 {
      continue
    }
    guard self.faces
      .iter()
      .find_first(f => f.loops.iter().any(l => l.iter().any(u => u.edge == e)))
      is Some(face) else {
      continue
    }
    let (origin, up) = match face.surface {
      Cylinder(frame~, ..) | Cone(frame~, ..) =>
        (frame.origin, unit_of(frame.x_axis.cross(frame.y_axis)))
      Sphere(frame~, ..) =>
        (frame.origin, -unit_of(frame.x_axis.cross(frame.y_axis)))
      _ => continue
    }
    let c = edge.parameters()
    let (a, b) = edge.interval
    let height = (t : Double) => (curve_at(c, t).0 - origin).dot(up)
    let step = (b - a) / 256.0
    let mut top = 0
    for i in 1..<256 {
      if height(a + step * i.to_double()) > height(a + step * top.to_double()) {
        top = i
      }
    }
    // at the seam it may be on either side
    let spans = if top == 0 {
      [(a, a + step), (b - step, b)]
    } else {
      let t = a + step * top.to_double()
      [(t - step, t + step)]
    }
    let mut t = a
    for span in spans {
      let mut lo = span.0
      let mut hi = span.1
      for _ in 0..<80 {
        let x = lo + (hi - lo) / 3.0
        let y = hi - (hi - lo) / 3.0
        if height(x) < height(y) {
          lo = x
        } else {
          hi = y
        }
      }
      if height((lo + hi) / 2.0) > height(t) {
        t = (lo + hi) / 2.0
      }
    }
    // square to the axis no point is the highest
    let mut low = height(a)
    for i in 1..<256 {
      low = fmin(low, height(a + step * i.to_double()))
    }
    if height(t) - low <= 1.0e-6 {
      continue
    }
    let start = curve_at(c, a).0
    if curve_at(c, t).0.dist(start) <= 1.0e-6 {
      continue
    }
    let vertex = self.vertices.length()
    self.vertices.push({ point: curve_at(c, t).0, tolerance: self.tolerance, })
    self.split_edge(e, [(t, vertex)]) |> ignore
  }
}

///|
/// Whether the cut runs along an edge two faces share, one on each side of the tool: it parts
/// the sheet there though it cuts no face.
fn Net::parted_at_joins(
  self : Net,
  parted : Parted,
  tool : Support,
  touch : Double,
) -> Bool raise SurfacesError {
  let sides = self.faces.map(f => tool.field(self.inner_point(f)))
  let count = self.uses()
  for e in parted.seams.keys() {
    if at(count, e) != 2 {
      continue
    }
    let mut above = false
    let mut below = false
    for i, f in self.faces {
      if f.loops.iter().any(l => l.iter().any(u => u.edge == e)) {
        if at(sides, i) > touch {
          above = true
        }
        if at(sides, i) < -touch {
          below = true
        }
      }
    }
    if above && below {
      return true
    }
  }
  false
}

///|
/// The sheet `body` cut where `tool` meets it, keeping what `keep` says. Each kept face is the
/// face of `body` (operand 0) it is a piece of, and keeps its name.
///
/// Covered: flat faces and walls swept straight, cut by planes, cylinders and walls where they
/// meet in straight lines, circles or a wall's own curve.
pub fn trim(
  body : @brep.Brep,
  tool : TrimTool,
  keep : Keep,
) -> Made raise SurfacesError {
  let net = Net::of(body, 0)
  if !net.is_open() {
    if tool is Sheet(_) {
      raise Refused("a whole-sheet trim takes two surface bodies")
    }
    raise NotCovered("trimming a solid")
  }
  keep.check()
  if tool is Curves(plane, chains, along) {
    return net.cut_by_curves(plane, chains, along, keep, body.tolerance)
  }
  let (tools, side, tol) = match tool {
    Plane(p) => {
      guard frame_ok(p) else {
        raise NotCovered("a cutting plane whose axes are not square units")
      }
      let t : ToolFace = {
        support: Plane(p.origin, unit_of(p.normal())),
        chart: Flat(p.origin, p.x, p.y),
        bound: None,
      }
      ([t], Some(t.support), meeting_tol(body, body))
    }
    Face(b, i) => {
      let t = face_tool(b, i)
      ([t], Some(t.support), meeting_tol(body, b))
    }
    Sheet(b) => {
      if !Net::of(b, 1).is_open() {
        raise Refused("a whole-sheet trim takes two surface bodies")
      }
      (sheet_tools(b), None, meeting_tol(body, b))
    }
    Curves(_, _, _) => raise Broken("curves are cut with on their own")
  }
  let parted = net.cut_by(tools, tol)
  match side {
    Some(s) =>
      if parted.cut == 0 {
        if net.parted_at_joins(parted, s, tol) {
          raise NotCovered("a tool that runs along an edge two faces share")
        }
        if s is Swept(_, _, _) {
          raise NotCovered("a cut by a spline wall carried on past its ends")
        }
        raise Refused("the tool does not cross the selected faces")
      }
    None => {
      let of = net.regions(parted.seams)
      let before = net.regions(Map([]))
      let count = (r : Array[Int32]) => {
        let seen : Map[Int32, Bool] = Map([])
        for x in r {
          seen[x] = true
        }
        seen.length()
      }
      if count(of) == count(before) {
        raise Refused(
          "the cutting surface does not part this surface: it misses it, only touches it, or ends inside it",
        )
      }
    }
  }
  net.take(parted, net.kept(parted, side, keep))
  if side is Some(Plane(_, _)) {
    net.part_ellipses(parted)
  }
  net.made()
}

///|
fn Net::is_open(self : Net) -> Bool raise SurfacesError {
  self.uses().contains(1)
}

///|
/// Whether every face lies on one surface, so that one face's surface stands for all.
fn on_one_surface(
  body : @brep.Brep,
  touch : Double,
) -> Bool raise SurfacesError {
  let net = Net::of(body, 0)
  let first = at(net.faces, 0).chart().support()
  for i in 1..<net.faces.length() {
    let f = at(net.faces, i)
    match (first, f.chart().support()) {
      (Plane(o, n), Plane(q, m)) =>
        if n.cross(m).len() > 1.0e-9 || (q - o).dot(n).abs() > touch {
          return false
        }
      (Round(o, z, r), Round(q, w, s)) => {
        let d = q - o
        if z.cross(w).len() > 1.0e-9 ||
          (r - s).abs() > touch ||
          (d - z.scale(d.dot(z))).len() > touch {
          return false
        }
      }
      _ => return false
    }
  }
  true
}

///|
/// How a surface of a mutual trim meets the other.
priv enum Meet {
  Cut(Net)
  Ends
  Reaches
  Short
}

///|
/// How `x` meets the surface of one face, carried on: `face_meet`, `relation`.
fn meet_face(
  x : @brep.Brep,
  tool : ToolFace,
  keep : Keep,
  tol : Double,
) -> Meet raise SurfacesError {
  let net = Net::of(x, 0)
  let touch = net.size() * 1.0e-6 + 1.0e-9
  let parted = net.cut_by([tool], tol)
  if parted.cut > 0 || net.parted_at_joins(parted, tool.support, touch) {
    net.take(parted, net.kept(parted, Some(tool.support), keep))
    return Cut(net)
  }
  if tool.support is Swept(_, _, _) {
    raise NotCovered("a cut by a spline wall carried on past its ends")
  }
  if net.ends_on(tool, touch) {
    Ends
  } else {
    Short
  }
}

///|
/// Whether the middle or an end of one of its boundary edges lies on the surface of `tool`.
fn Net::ends_on(
  self : Net,
  tool : ToolFace,
  touch : Double,
) -> Bool raise SurfacesError {
  let count = self.uses()
  for i, e in self.edges {
    if at(count, i) != 1 {
      continue
    }
    let (a, b) = e.interval
    let middle = curve_at(e.parameters(), (a + b) / 2.0).0
    for
      p in [
        middle,
        at(self.vertices, e.ends.0).point,
        at(self.vertices, e.ends.1).point,
      ] {
      if tool.support.field(p).abs() <= touch {
        return true
      }
    }
  }
  false
}

///|
/// How `x` meets a sheet whose faces lie on several surfaces: `sheet_meet`.
fn meet_sheet(
  x : @brep.Brep,
  sheet : @brep.Brep,
  keep : Keep,
  name : String,
  tol : Double,
) -> Meet raise SurfacesError {
  let net = Net::of(x, 0)
  let touch = net.size() * 1.0e-6 + 1.0e-9
  let tools = sheet_tools(sheet)
  let parted = net.cut_by(tools, tol)
  let of = net.regions(parted.seams)
  let before = net.regions(Map([]))
  if of != before {
    let first : Map[Int32, Int32] = Map([])
    for i, r in of {
      match first.get(at(before, i)) {
        None => first[at(before, i)] = r
        Some(q) =>
          if q != r {
            net.take(parted, net.kept(parted, None, keep))
            return Cut(net)
          }
      }
    }
  }
  // it parts nothing: whether the two touch, and where
  let whole = Net::of(x, 0)
  let other = Net::of(sheet, 0)
  let count = whole.uses()
  let mut nearest = (@double.infinity, 0)
  for i, g in other.faces {
    let points = []
    for l in g.loops {
      for u in l {
        for s in at(other.edges, u.edge).samples(16) {
          points.push(s.1)
        }
      }
    }
    for p in points {
      for f in whole.faces {
        let d = whole.distance_to(f, p)
        if d < nearest.0 {
          nearest = (d, i)
        }
        if d <= touch {
          // on its boundary, or inside it?
          let mut rim = @double.infinity
          for k, e in whole.edges {
            if at(count, k) == 1 {
              rim = fmin(rim, nearest_on(e.parameters(), e.interval, p).1)
            }
          }
          if rim > touch {
            raise Refused(
              "the other surface meets the \{name} surface only inside it and does not cut it through: make it reach across the \{name} surface, or end on its edge",
            )
          }
        }
      }
    }
  }
  for e in whole.edges {
    for s in e.samples(16) {
      for i, g in other.faces {
        let d = other.distance_to(g, s.1)
        if d < nearest.0 {
          nearest = (d, i)
        }
      }
    }
  }
  if nearest.0 <= touch {
    return Ends
  }
  // ending on it is reaching it, which needs no cut to be tried
  let tool = face_tool(sheet, nearest.1)
  if !(tool.support is Swept(_, _, _)) && whole.ends_on(tool, touch) {
    return Reaches
  }
  match meet_face(x, tool, keep, tol) {
    Short => Short
    _ => Reaches
  }
}

///|
/// The sheets `a` and `b` trimmed by each other, each keeping what its `keep` says: each cut
/// where the other's surface meets it (carried on where the other is one surface, as it is where
/// it is several). One that ends on the other stays whole. Each result's faces are its own
/// sheet's (operand 0), keeping their names; sew the two with `stitch` for the feature's
/// `stitch` option.
///
/// With `extend`, a surface that stops short of the other is first extended to it, its side
/// nearest the other in its own surface; without, that is refused as the original refuses it.
pub fn mutual_trim(
  a : @brep.Brep,
  b : @brep.Brep,
  keep_a : Keep,
  keep_b : Keep,
  extend_ : Bool,
) -> (Made, Made) raise SurfacesError {
  for x in [(a, "first"), (b, "second")] {
    if !Net::of(x.0, 0).is_open() {
      raise Refused(
        "the \{x.1} body is a solid: a mutual trim takes two surfaces",
      )
    }
  }
  keep_a.check()
  keep_b.check()
  let tol = meeting_tol(a, b)
  let one = x => on_one_surface(x, Net::of(x, 0).size() * 1.0e-6 + 1.0e-9)
  let one_a = one(a)
  let one_b = one(b)
  let meet = (x, other, one : Bool, keep, name) => {
    if one {
      meet_face(x, face_tool(other, 0), keep, tol)
    } else {
      meet_sheet(x, other, keep, name, tol)
    }
  }
  let ma = meet(a, b, one_b, keep_a, "first")
  let mb = meet(b, a, one_a, keep_b, "second")
  let a_short = ma is Short || (ma is Reaches && mb is (Cut(_) | Ends))
  let b_short = mb is Short || (mb is Reaches && ma is (Cut(_) | Ends))
  for x in [(a_short, "first"), (b_short, "second")] {
    if x.0 && !extend_ {
      raise Refused(
        "the \{x.1} surface does not reach the other one: extend it to meet",
      )
    }
  }
  let single = Net::of(a, 0).faces.length() == 1 &&
    Net::of(b, 0).faces.length() == 1
  // short of one surface, up to it; short of a sheet, up to that as it is once extended itself
  let reach = (x, other, one : Bool, sheet : @brep.Brep, name) => {
    let edges = Net::of(x, 0).nearest_side(if one { other } else { sheet }, one)
    let limit : ExtendLimit = if one {
      UpToFace(other, 0)
    } else {
      UpToBody(sheet)
    }
    extend_sheet(x, edges, Natural, limit) catch {
      Refused(why) =>
        if single {
          raise Refused(why)
        } else {
          raise Refused(
            "the \{name} surface can't be extended to meet the other one: \{why}",
          )
        }
      e => raise e
    }
  }
  let grown = (m : Made?, x) => {
    match m {
      Some(m) => m.body
      None => x
    }
  }
  let mut ga : Made? = None
  let mut gb : Made? = None
  if one_b || !one_a {
    if a_short {
      ga = Some(reach(a, b, one_b, b, "first"))
    }
    // of two single faces the second is met by the first as grown
    if b_short && !(single && a_short) {
      gb = Some(reach(b, a, one_a, grown(ga, a), "second"))
    }
  } else {
    if b_short {
      gb = Some(reach(b, a, one_a, a, "second"))
    }
    if a_short {
      ga = Some(reach(a, b, one_b, grown(gb, b), "first"))
    }
  }
  let made = (m : Meet, x, own : Made?, other : Made?, keep, name) => {
    if own is Some(own) {
      return own
    }
    let m = match (m, other) {
      // what the other, extended, makes of it
      (Reaches, Some(other)) => meet_sheet(x, other.body, keep, name, tol)
      (Short, Some(other)) if single =>
        meet_face(x, face_tool(other.body, 0), keep, tol)
      _ => m
    }
    match m {
      Cut(net) => net.made()
      Ends => Net::of(x, 0).made()
      Short if single && extend_ =>
        reach(x, grown(other, x), true, grown(other, x), name)
      _ => raise NotCovered("two sheets that reach past one another's edges")
    }
  }
  (made(ma, a, ga, gb, keep_a, "first"), made(mb, b, gb, ga, keep_b, "second"))
}

///|
/// The middles of the boundary edges on the side nearest `other`: `nearest_boundary_edge`, and
/// for several faces `nearest_boundary_run`, the edge nearest and those that run on from it
/// across the joins of its faces. Nearest by the surface of `other`'s face (`one`), else by the
/// faces themselves.
fn Net::nearest_side(
  self : Net,
  other : @brep.Brep,
  one : Bool,
) -> Array[@values.Vec3] raise SurfacesError {
  let count = self.uses()
  let middle = (e : NEdge) => {
    curve_at(e.parameters(), (e.interval.0 + e.interval.1) / 2.0).0
  }
  let whole = Net::of(other, 0)
  let tool = face_tool(other, 0)
  let gap = (p : @values.Vec3) => {
    if one {
      return tool.support.field(p).abs()
    }
    let mut least = @double.infinity
    for f in whole.faces {
      least = fmin(least, whole.distance_to(f, p))
    }
    least
  }
  let rim = []
  let joins = []
  for i, e in self.edges {
    if at(count, i) == 1 {
      rim.push(e)
    } else if at(count, i) > 1 {
      joins.push(e.ends.0)
      joins.push(e.ends.1)
    }
  }
  let mut best : (Double, Int32)? = None
  for k, e in rim {
    let d = gap(middle(e))
    if d.is_finite() && (best is None || (best is Some((b, _)) && d < b)) {
      best = Some((d, k))
    }
  }
  guard best is Some((_, first)) else {
    raise Refused("the surface has no boundary edge to extend")
  }
  let run = [first]
  if self.faces.length() > 1 {
    let ends = at(rim, first).ends
    let open = [(first, ends.0), (first, ends.1)]
    while open.pop() is Some((from, v)) {
      if !joins.contains(v) {
        continue
      }
      let on = []
      for k, e in rim {
        if k != from && (e.ends.0 == v || e.ends.1 == v) {
          on.push(k)
        }
      }
      guard on is [k] else { continue }
      if !run.contains(k) {
        run.push(k)
        let (s, e) = at(rim, k).ends
        open.push((k, if s == v { e } else { s }))
      }
    }
  }
  run.map(k => middle(at(rim, k)))
}
