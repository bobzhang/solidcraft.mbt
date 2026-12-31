// A point or a plane part of the way along an edge or a sketch curve, by its
// length. Ported from `along`, `resolve_path` and `path_at` of crates/doc/src/construct.rs for straight and round ones and
// chains of them.

///|
/// A straight or round path.
priv enum Way {
  Straight(@values.Vec3, @values.Vec3)
  /// From the first direction towards the second, by an angle.
  Round(@values.Vec3, @values.Vec3, @values.Vec3, Double)
  /// One after the other, each with whether it is walked against its own direction.
  Chain(Array[(Way, Bool)])
}

///|
fn Way::length(self : Way) -> Double {
  match self {
    Straight(a, b) => (b - a).len()
    Round(_, x, _, turn) => x.len() * turn
    Chain(ways) => ways.fold(init=0.0, (sum, w) => sum + w.0.length())
  }
}

///|
/// The piece of a chain at `t` of its length, and how far along that piece, the way it is walked
/// (`piece_at`).
fn way_piece(ways : Array[(Way, Bool)], t : Double) -> (Int32, Double) {
  if ways.length() < 2 || !(t >= 0.0 && t <= 1.0) {
    return (0, t)
  }
  let mut left = t * Way::Chain(ways).length()
  for i, w in ways {
    let length = w.0.length()
    if left <= length {
      return (i, if length > 0.0 { fmin(left / length, 1.0) } else { 0.0 })
    }
    left -= length
  }
  (ways.length() - 1, 1.0)
}

///|
fn Way::at(self : Way, t : Double) -> @values.Vec3 {
  match self {
    Straight(a, b) => a + (b - a).scale(t)
    Round(center, x, y, turn) =>
      center + (x.scale(@det.cos(turn * t)) + y.scale(@det.sin(turn * t)))
    Chain(ways) => {
      let (i, u) = way_piece(ways, t)
      match ways.get(i) {
        Some((w, back)) => w.at(if back { 1.0 - u } else { u })
        None => @values.vec3_zero
      }
    }
  }
}

///|
/// Which way it runs at `t`.
fn Way::toward(self : Way, t : Double) -> @values.Vec3 {
  match self {
    Straight(a, b) => b - a
    Round(_, x, y, turn) =>
      y.scale(@det.cos(turn * t)) - x.scale(@det.sin(turn * t))
    Chain(ways) => {
      let (i, u) = way_piece(ways, t)
      match ways.get(i) {
        Some((w, true)) => -w.toward(1.0 - u)
        Some((w, false)) => w.toward(u)
        None => @values.vec3_zero
      }
    }
  }
}

///|
/// The cosine of the angle within which curves run on smoothly into each other: 2 degrees.
let smooth_cosine : Double = @det.cos(@values.TAU / 180.0)

///|
/// The order the smooth chain through way `i` is walked, each with whether it runs against its own
/// direction, from the far end behind to the far end ahead; a closed one starts where `i` starts.
/// None when nothing goes on from `i` (`tangent_chain_order`). `None` in `ways` is a curve between
/// the two points that can't be walked.
fn smooth_order(
  ways : Array[(Way?, @values.Vec3, @values.Vec3)],
  i : Int32,
  branches : String,
) -> Array[(Int32, Bool)]? raise Failure {
  let ends = ways.map(w => {
    w.0.map(way => {
      let unit = (v : @values.Vec3) => {
        @geom.directed_unit(v).unwrap_or(@values.vec3_zero)
      }
      (unit(way.toward(0.0)), unit(way.toward(1.0)))
    })
  })
  guard ends.get(i) is Some(Some(own)) else { return None }
  let taken = ways.map(_ => false)
  taken[i] = true
  let walk = (at : @values.Vec3, dir : @values.Vec3) => {
    let out : Array[(Int32, Bool)] = []
    let mut at = at
    let mut dir = dir
    while true {
      let near = (p : @values.Vec3) => {
        (p - at).len() <= 1.0e-6 * (1.0 + at.len())
      }
      let next = []
      for k, w in ways {
        if k == i || out.any(o => o.0 == k) {
          continue
        }
        let (_, start, end) = w
        match ends[k] {
          Some((first, last)) =>
            if near(start) && first.dot(dir) >= smooth_cosine {
              next.push((k, false, end, last))
            } else if near(end) && (-last).dot(dir) >= smooth_cosine {
              next.push((k, true, start, -first))
            }
          None =>
            if near(start) || near(end) {
              raise Failure::NotCovered(
                "a chain beside a curve that is no line or circle",
              )
            }
        }
      }
      match next {
        [(k, back, p, d)] if !taken[k] => {
          taken[k] = true
          out.push((k, back))
          at = p
          dir = d
        }
        [] | [_] => break
        _ => raise Failure::Invalid(branches)
      }
    }
    out
  }
  let (_, start, end) = ways[i]
  let ahead = walk(end, own.1)
  let behind = walk(start, -own.0)
  if ahead.is_empty() && behind.is_empty() {
    return None
  }
  let order = behind.rev().map(o => (o.0, !o.1))
  order.push((i, false))
  order.append(ahead)
  Some(order)
}

///|
/// The smooth chain of edges through `edge`, and the edge of each piece: the edges that smooth
/// joins reach from it, walked from vertex to vertex, past a corner between two of them too
/// (`chain_order`).
fn edge_chain(
  brep : @brep.Brep,
  edge : @brep.Edge,
) -> (Way, Array[@brep.Edge]) raise Failure {
  let alone = (edge_way(edge), [edge])
  let ways = brep.edges.map(e => {
    try edge_way(e) catch {
      _ => None
    } noraise {
      way => Some(way)
    }
  })
  let at_vertex : Map[Int32, Array[Int32]] = Map([])
  let mut own = -1
  for k, e in brep.edges {
    if physical_equal(e, edge) {
      own = k
    }
    for v in [e.vertices.0, e.vertices.1] {
      at_vertex.get_or_init(v, () => []).push(k)
    }
  }
  guard ways.get(own) is Some(_) else { return alone }
  // Which way edge `k` leaves its vertex `v`.
  let leaves = (k : Int32, v : Int32) => {
    guard ways.get(k) is Some(Some(way)) && brep.edges.get(k) is Some(e) else {
      return []
    }
    let out = []
    for
      end in [(e.vertices.0, way.toward(0.0)), (e.vertices.1, -way.toward(1.0))] {
      if end.0 == v && @geom.directed_unit(end.1) is Some(unit) {
        out.push(unit)
      }
    }
    out
  }
  let members = [own]
  let mut next = 0
  while next < members.length() {
    let k = members[next]
    next += 1
    guard brep.edges.get(k) is Some(e) else { continue }
    for v in [e.vertices.0, e.vertices.1] {
      for other in at_vertex.get(v).unwrap_or([]) {
        if other == k || members.contains(other) {
          continue
        }
        if ways.get(other) is Some(None) {
          raise NotCovered("a chain beside a curve that is no line or circle")
        }
        if leaves(k, v).any(a => {
            leaves(other, v).any(b => a.dot(b) <= -smooth_cosine)
          }) {
          members.push(other)
        }
      }
    }
  }
  if members.length() < 2 {
    return alone
  }
  let ends_at = (v : Int32) => {
    at_vertex.get(v).unwrap_or([]).filter(k => members.contains(k))
  }
  let taken = [own]
  let walk = (from : Int32) => {
    let out = []
    let mut at = from
    while ends_at(at).iter().find_first(k => !taken.contains(k)) is Some(k) &&
          brep.edges.get(k) is Some(e) {
      taken.push(k)
      let back = e.vertices.0 != at
      out.push((k, back))
      at = if back { e.vertices.0 } else { e.vertices.1 }
    }
    out
  }
  let ahead = walk(edge.vertices.1)
  let behind = walk(edge.vertices.0)
  let order = behind.rev().map(o => (o.0, !o.1))
  order.push((own, false))
  order.append(ahead)
  if order.length() != members.length() ||
    members.any(k => {
      brep.edges.get(k) is Some(e) &&
      (ends_at(e.vertices.0).length() > 2 || ends_at(e.vertices.1).length() > 2)
    }) {
    raise Invalid(
      "the tangent chain branches at a vertex, so it has no one way round: turn Tangent chain off or pick an edge of a chain that doesn't branch",
    )
  }
  chained(Some(order), k => ways.get(k).unwrap_or(None), k => brep.edges.get(k)).unwrap_or(
    alone,
  )
}

///|
/// The chain of ways in `order`, and what each piece is.
fn[T] chained(
  order : Array[(Int32, Bool)]?,
  way : (Int32) -> Way?,
  what : (Int32) -> T?,
) -> (Way, Array[T])? {
  guard order is Some(order) else { return None }
  let ways = []
  let whats = []
  for o in order {
    guard way(o.0) is Some(w) && what(o.0) is Some(e) else { return None }
    ways.push((w, o.1))
    whats.push(e)
  }
  Some((Chain(ways), whats))
}

///|
/// The smooth chain of sketch curves of a kind (drawn or construction) through the one picked
/// (`sketch_chain`).
fn Run::curve_chain_way(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> Way raise Failure {
  let alone = self.curve_way(f, fields)
  let ss = self.sketch_for(f, whole(fields.get("sketch")).unwrap_or(0))
  let id = text_in(fields, "curve").unwrap_or("")
  guard ss.sketch.curves.iter().find_first(c => c.id == id) is Some(picked) else {
    return alone
  }
  if picked.infinite || picked.centerline {
    return alone
  }
  if !picked.construction && ss.sketch.has_drawn_wires() {
    raise NotCovered("a chain in a sketch with 3D curves")
  }
  let mut own = -1
  let ways = []
  for c in ss.sketch.curves {
    if c.infinite || c.centerline || c.construction != picked.construction {
      continue
    }
    if c.id == id {
      own = ways.length()
    }
    let picked = fields.copy()
    picked["curve"] = Json::string(c.id)
    let way = self.curve_way(f, picked)
    ways.push((Some(way), way.at(0.0), way.at(1.0)))
  }
  let order = smooth_order(
    ways, own, "the tangent chain branches at a point, so it has no one way round: turn Tangent chain off or pick a curve of a chain that doesn't branch",
  )
  chained(order, k => ways.get(k).bind(w => w.0), k => Some(k)).map_or(alone, c => {
    c.0
  })
}

///|
/// The point a construction point `along_path` stands at.
fn Run::point_along(
  self : Run,
  f : Feature,
  def : Map[String, Json],
) -> @values.Vec3 raise Failure {
  self.path_place(f, def).0
}

///|
/// The plane square to a path where `def` says.
fn Run::plane_along(
  self : Run,
  f : Feature,
  def : Map[String, Json],
) -> @values.Plane raise Failure {
  let (p, way, run, by, beside) = self.path_place(f, def)
  if is_on(def, "lie_along") {
    guard by.inverse() is Some(back) else { raise Invalid("degenerate plane") }
    let there = back.point(p)
    let walls = beside.map(wall => {
      guard wall(there) is Some(n) else {
        raise Failure::NotCovered(
          "a plane that lies along the edge of a curved face",
        )
      }
      by.vector(n)
    })
    let directions = path_directions(t => by.vector(run.toward(t)))
    return plane_along_path(p, way, walls, directions) catch {
      NoDirection =>
        raise Failure::Invalid(
          "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
        )
      LineSquareToPlane =>
        raise Failure::Invalid(
          "the path runs square to its own plane here, so no plane lies along it here: pick another position, or Across",
        )
      e => raise worded(e, no_words)
    }
  }
  guard plane_from_normal(p, way) is Some(plane) else {
    raise Invalid("degenerate plane")
  }
  plane
}

///|
/// The point part of the way along the path of `def`, which way the path runs there, the path and
/// where its body stands, and the ways out of the faces beside it.
fn Run::path_place(
  self : Run,
  f : Feature,
  def : Map[String, Json],
) -> (
  @values.Vec3,
  @values.Vec3,
  Way,
  Placement,
  Array[(@values.Vec3) -> @values.Vec3?],
) raise Failure {
  let t = self.value_of(def, "t", Unitless)
  let (kind, fields) = reference(def.get("path"))
  let (way, by, beside) = match kind {
    "edge" => {
      let (_, brep, edge, by) = self.picked_edge(f, fields)
      self.say_of_ends(edge)
      if is_on(def, "chain") {
        let (way, edges) = edge_chain(brep, edge)
        let at = match way {
          Chain(ways) => way_piece(ways, t).0
          _ => 0
        }
        (way, by, walls_beside(brep, edges.get(at).unwrap_or(edge)))
      } else {
        (edge_way(edge), by, walls_beside(brep, edge))
      }
    }
    "sketch_curve" => {
      let way = if is_on(def, "chain") {
        self.curve_chain_way(f, fields)
      } else {
        self.curve_way(f, fields)
      }
      (way, Placement::identity(), [])
    }
    _ => raise Invalid("pick an edge or sketch curve as the path")
  }
  if !(t >= 0.0 && t <= 1.0) {
    raise Invalid(
      "t is \{shown(t)}: a point along a path is 0 (its start) to 1 (its end) of the way along it",
    )
  }
  (by.point(way.at(t)), by.vector(way.toward(t)), way, by, beside)
}

///|
fn edge_way(edge : @brep.Edge) -> Way raise Failure {
  let (t0, t1) = edge.interval
  let (a, b) = (curve_point(edge, t0), curve_point(edge, t1))
  match edge.curve {
    Line(..) => Straight(a, b)
    Circle(frame~, ..) => {
      let center = frame.origin
      let x = a - center
      let axis = frame.x_axis.cross(frame.y_axis)
      // Which way it runs about the axis.
      let near = curve_point(edge, t0 + (t1 - t0) * 1.0e-3) - center
      let axis = if x.cross(near).dot(axis) < 0.0 { -axis } else { axis }
      let y = axis.cross(x)
      let end = b - center
      let turn = if edge.vertices.0 == edge.vertices.1 {
        @values.TAU
      } else {
        let turn = @det.atan2(end.dot(y), end.dot(x))
        if turn <= 0.0 {
          turn + @values.TAU
        } else {
          turn
        }
      }
      Round(center, x, y, turn)
    }
    _ => raise NotCovered("a point along a curve that is no line or circle")
  }
}

///|
fn Run::curve_way(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> Way raise Failure {
  let ss = self.sketch_for(f, whole(fields.get("sketch")).unwrap_or(0))
  let id = text_in(fields, "curve").unwrap_or("")
  guard ss.sketch.curve_index(id) is Some(i) else {
    if ss.sketch.has_drawn_wires() {
      raise NotCovered("a point along a 3D curve")
    }
    raise Unknown("curve `\{id}`")
  }
  let world = p => ss.plane.to_world(p)
  // A circle from its rightmost point.
  if ss.curve(id) is Some({ kind: Circle(c~, r~), .. }) &&
    ss.sketch.point(c) is Some(center) {
    let c = world(center)
    return Round(
      c,
      world({ x: center.x + r, y: center.y, }) - c,
      world({ x: center.x, y: center.y + r, }) - c,
      @values.TAU,
    )
  }
  match @sketch.line_or_arc_seg(ss.sketch, i) {
    Some(Line(a~, b~)) => Straight(world(a), world(b))
    Some(Arc(center~, radius~, start~, sweep~)) => {
      let c = world(center)
      let on = (a : Double) => {
        world({
          x: center.x + radius * @det.cos(a),
          y: center.y + radius * @det.sin(a),
        }) -
        c
      }
      let quarter = if sweep < 0.0 {
        -@values.TAU / 4.0
      } else {
        @values.TAU / 4.0
      }
      Round(c, on(start), on(start + quarter), sweep.abs())
    }
    _ => raise NotCovered("a point along a curve that is no line or circle")
  }
}

///|
/// The ways out of the faces beside an edge.
fn walls_beside(
  brep : @brep.Brep,
  edge : @brep.Edge,
) -> Array[(@values.Vec3) -> @values.Vec3?] {
  let faced = BoneBody::of(brep)
  let walls = []
  for i, face in brep.faces {
    let beside = face.loops.any(l => {
      l is Edges(edges=uses) &&
      uses.any(u => brep.edges.get(u.edge) is Some(e) && physical_equal(e, edge))
    })
    if beside {
      walls.push(
        outward_of(
          analytic_of(face.surface),
          faced.forward.get(i).unwrap_or(None),
          faced.outward.get(i).unwrap_or(None),
        ),
      )
    }
  }
  walls
}

///|
/// How many even steps a path's direction is first read at.
const PATH_STEPS = 16

///|
/// At most this many of a path's directions are read.
const PATH_READS_MAX = 256

///|
/// A step narrower than this is not halved again.
const PATH_STEP_NARROWEST : Double = 1.0e-6

///|
/// A path's unit directions at steps along it (`path_directions`).
fn path_directions(
  direction_at : (Double) -> @values.Vec3,
) -> Array[@values.Vec3] {
  let read = (s : Double) => {
    @geom.directed_unit(direction_at(s)).map(unit => (s, unit))
  }
  let even = []
  for k in 0..<=PATH_STEPS {
    if read(k.to_double() / PATH_STEPS.to_double()) is Some(at) {
      even.push(at)
    }
  }
  let mut reads = PATH_STEPS + 1
  let directions = []
  let mut before = None
  for end in even {
    guard before is Some(start) else {
      directions.push(end.1)
      before = Some(end)
      continue
    }
    let mut from : (Double, @values.Vec3) = start
    let ahead = [end]
    while ahead.last() is Some(to) {
      let middle = if reads < PATH_READS_MAX &&
        to.0 - from.0 > PATH_STEP_NARROWEST {
        reads += 1
        read(0.5 * (from.0 + to.0))
      } else {
        None
      }
      if middle is Some(m) {
        if from.1.dot(m.1) <= 0.0 || m.1.dot(to.1) <= 0.0 {
          ahead.push(m)
          continue
        }
        directions.push(m.1)
      }
      directions.push(to.1)
      from = to
      ahead.pop() |> ignore
    }
    before = Some(end)
  }
  directions
}

///|
/// The plane that lies along a path at `origin`, where it runs along `tangent`: square to the
/// plane the path turns in, facing out of its turn, or the side of the wall nearest its normal
/// (`plane_along_path`).
fn plane_along_path(
  origin : @values.Vec3,
  tangent : @values.Vec3,
  walls : Array[@values.Vec3],
  directions : Array[@values.Vec3],
) -> @values.Plane raise DatumRefusal {
  all_finite([origin, tangent])
  all_finite(directions)
  let tangent = unit_of(tangent)
  let ext = datum_extent([origin])
  let turns = []
  let mut last : @values.Vec3? = None
  for d in directions {
    if last is Some(a) {
      turns.push((a.cross(d), a.dot(d)))
    }
    last = Some(d)
  }
  let mut widest = @values.vec3_zero
  for t in turns {
    if t.0.len() >= widest.len() {
      widest = t.0
    }
  }
  let mut spanned = @values.vec3_zero
  for t in turns {
    spanned = if t.0.dot(widest) < 0.0 { spanned - t.0 } else { spanned + t.0 }
  }
  if tilt_within(spanned.len(), ext) {
    raise NoDirection
  }
  let axis = unit_of(spanned)
  let angles = turns.map(t => @det.atan2(t.0.dot(axis), t.1))
  let total = angles.fold(init=0.0, (a, b) => a + b)
  let sense = if tilt_within(total, ext) {
    angles.iter().find_first(a => !tilt_within(a, ext)).unwrap_or(1.0)
  } else {
    total
  }
  let up = if sense < 0.0 { -axis } else { axis }
  let out = tangent.cross(up)
  if tilt_within(out.len(), ext) {
    raise LineSquareToPlane
  }
  let normal = unit_of(out)
  let mut wall = 0.0
  for w in walls {
    if @geom.directed_unit(w) is Some(unit) {
      let cos = unit.dot(normal)
      if cos.abs() >= 0.5 && cos.abs() >= wall.abs() {
        wall = cos
      }
    }
  }
  framed(origin, if wall < 0.0 { -normal } else { normal }, tangent)
}
