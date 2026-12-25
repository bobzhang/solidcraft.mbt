// Many edges chosen at once for a tool: a loop, parallel ones, sharp ones. The rules are those of
// crates/engine/src/cmd/edit.rs (`select.edge_loop`, `select.parallel_edges`, `select.sharp_edges`).

///|
/// `{how, body, edge?, face?, angle?, side?}` → `{edges, faces?, face?, unsure?}` or `{error}`.
/// `how` is "loop", "parallel" or "sharp"; `side` "outward" or "inward" takes only such corners,
/// and `unsure` counts those of which it can't be told. `faces` are those that have a loop with
/// the edge, the usual one first.
#export_name("choose_edges")
pub fn choose_edges(text : String) -> String {
  let answer = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let fields = fields_of(Some(@json.parse(text)))
    let (_, b, brep) = s.body_meant(fields.get("body"))
    match fields.get("how") {
      Some(String("loop")) =>
        loop_of(b, brep, edge_meant(b, brep, fields), fields)
      Some(String("parallel")) =>
        parallel_to(b, brep, edge_meant(b, brep, fields))
      Some(String("sharp")) => sharp_ones(brep, fields)
      _ => raise Unfit("There is no such way to choose edges.")
    }
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
fn edge_meant(
  b : @build.Shown,
  brep : @brep.Brep,
  fields : Map[String, Json],
) -> Int32 raise Unfit {
  let e = whole_or(fields, "edge", -1)
  if e < 0 || e >= brep.edges.length() {
    raise Unfit("\{b.title} has no such edge.")
  }
  e
}

///|
fn whole_numbers(list : Array[Int32]) -> Json {
  Json::array(list.map(n => Json::number(n.to_double())))
}

///|
fn loop_of(
  b : @build.Shown,
  brep : @brep.Brep,
  edge : Int32,
  fields : Map[String, Json],
) -> Json raise Unfit {
  // The faces with the edge in one of their loops: flat ones first, then those with several loops.
  let found : Array[(Int32, Int32, Array[Int32])] = []
  for f, face in brep.faces {
    for one in face.loops {
      guard one is Edges(edges~) && edges.any(e => e.edge == edge) else {
        continue
      }
      let taken = []
      for e in edges {
        if !taken.contains(e.edge) {
          taken.push(e.edge)
        }
      }
      let rank = (if face.surface is Plane(..) { 0 } else { 2 }) +
        (if face.loops.length() > 1 { 0 } else { 1 })
      found.push((rank, f, taken))
      break
    }
  }
  found.sort_by((p, q) => {
    let by = p.0.compare(q.0)
    if by == 0 {
      p.1.compare(q.1)
    } else {
      by
    }
  })
  let wanted = whole_or(fields, "face", -1)
  let at = if wanted < 0 {
    found.get(0)
  } else {
    found.search_by(one => one.1 == wanted).map(i => found[i])
  }
  guard at is Some((_, face, edges)) else {
    raise Unfit("No face of \{b.title} has that edge in a loop.")
  }
  Json::object({
    "edges": whole_numbers(edges),
    "face": Json::number(face.to_double()),
    "faces": whole_numbers(found.map(one => one.1)),
  })
}

///|
/// Lines within this angle are parallel: a hundredth of a degree, as in the kernel.
const PARALLEL_ANGLE : Double = 1.7453292519943296e-4

///|
fn direction_of(edge : @brep.Edge) -> @values.Vec3? {
  guard edge.curve is Line(start~, end~) else { return None }
  (end - start).normalized()
}

///|
fn parallel_to(
  b : @build.Shown,
  brep : @brep.Brep,
  edge : Int32,
) -> Json raise Unfit {
  guard direction_of(brep.edges[edge]) is Some(way) else {
    raise Unfit("That edge of \{b.title} isn't straight.")
  }
  let edges = []
  for i, e in brep.edges {
    if direction_of(e) is Some(d) && d.cross(way).len() <= PARALLEL_ANGLE {
      edges.push(i)
    }
  }
  Json::object({ "edges": whole_numbers(edges) })
}

///|
/// Below this angle in degrees two faces run on into each other.
const TANGENT_DEG : Double = 1.0

///|
fn sharp_ones(brep : @brep.Brep, fields : Map[String, Json]) -> Json raise {
  let angle = number_or(fields, "angle", 30.0)
  if !(angle >= TANGENT_DEG && angle <= 179.0) {
    raise Unfit("The angle is a number from 1 to 179 degrees.")
  }
  let outward = match fields.get("side") {
    Some(String("outward")) => Some(true)
    Some(String("inward")) => Some(false)
    _ => None
  }
  let caster = if outward is Some(_) {
    Some(@boolean.Caster::new(brep))
  } else {
    None
  }
  let edges = []
  let mut unsure = 0
  let limits = { ..@inspect.SeamLimits::usual(), angle: TANGENT_DEG, }
  for seam in @inspect.continuity(brep, limits~).seams {
    guard seam.order is Some(_) &&
      seam.worst.get(1) is Some(worst) &&
      worst.value > angle else {
      continue
    }
    if caster is Some(caster) {
      match is_outward(brep, caster, seam) {
        None => {
          unsure += 1
          continue
        }
        side => if side != outward { continue }
      }
    }
    edges.push(seam.edge)
  }
  Json::object({
    "edges": whole_numbers(edges),
    "unsure": Json::number(unsure.to_double()),
  })
}

///|
/// Whether the faces of an edge make an outward corner at its middle: then each face leaves the
/// edge away from where the other one looks. `None` where that can't be told.
fn is_outward(
  brep : @brep.Brep,
  caster : @boolean.Caster,
  seam : @inspect.Seam,
) -> Bool? {
  guard brep.edges.get(seam.edge) is Some(edge) &&
    edge.uses is [a, b] &&
    seam.points.get(seam.points.length() / 2) is Some(p) else {
    return None
  }
  let na = caster.outward(a.face, p) catch { _ => return None }
  let nb = caster.outward(b.face, p) catch { _ => return None }
  let side = (face : Int32, own : @values.Vec3, other : @values.Vec3) => {
    guard (other - own.scale(dot(other, own))).normalized() is Some(up) else {
      return None
    }
    for part in [1.0e-3, 1.0e-4, 1.0e-5] {
      let step = seam.length * part
      let on = (way : Double) => {
        caster.on_face(face, p + up.scale(way * step), step * 0.25) catch {
          _ => false
        }
      }
      match (on(-1.0), on(1.0)) {
        (true, false) => return Some(true)
        (false, true) => return Some(false)
        _ => ()
      }
    }
    None
  }
  match (side(a.face, na, nb), side(b.face, nb, na)) {
    (Some(x), Some(y)) => if x == y { Some(x) } else { None }
    (Some(x), None) | (None, Some(x)) => Some(x)
    _ => None
  }
}
