// Vertex Chamfer. Ported from its arm and `vertex_chamfer_body` in `crates/doc/src/eval.rs`,
// `crates/kernel-solidcore/src/vertex_chamfer.rs`, `solidcore/crates/solidcore-ops/src/vertex_chamfer.rs`
// (the refusals' words) and `solidcore/crates/solidcore-local/src/vertex_chamfer.rs` (`plan`).

///|
/// A corner of three straight edges to cut off: its edges in the order the distances go to them,
/// and the points the cut goes through.
priv struct CornerCut {
  vertex : Int32
  at : @values.Vec3
  edges : Array[Int32]
  points : Array[@values.Vec3]
  distances : Array[Double]
  volume : Double
}

///|
fn spot_text(p : @values.Vec3) -> String {
  "[\{p.x}, \{p.y}, \{p.z}]"
}

///|
fn vertex_refused(why : String) -> Failure {
  Kernel("Vertex Chamfer: \{why}")
}

///|
/// How far rounding may put a length asked for past the edge's own.
fn length_round_tol(
  a : @values.Vec3,
  b : @values.Vec3,
  length : Double,
) -> Double {
  if length <= 0.0 {
    return 0.0
  }
  let d = b - a
  let axis_err = d.x.abs() * fmax(a.x.abs(), b.x.abs()) +
    d.y.abs() * fmax(a.y.abs(), b.y.abs()) +
    d.z.abs() * fmax(a.z.abs(), b.z.abs())
  let dir_scale = fmax(axis_err / length, length)
  fmin(64.0 * 2.220446049250313e-16 * dir_scale, 1.0e-7 * length)
}

///|
/// The corner's edges in the order the distances go to them: the one most along X, the one of
/// the others most along Y, the last. Ties go by the rest of the way they run.
fn corner_order(
  at : @values.Vec3,
  edges : Array[(Int32, @values.Vec3)],
) -> Array[(Int32, @values.Vec3)]? {
  let grid = (v : Double) => (v / 1.0e-9).round()
  let left : Array[(Int32, @values.Vec3, @values.Vec3)] = []
  for e in edges {
    guard (e.1 - at).normalized() is Some(u) else { return None }
    left.push((e.0, e.1, u))
  }
  let key = (e : (Int32, @values.Vec3, @values.Vec3)) => {
    let (_, far, u) = e
    [
      grid(u.x.abs()),
      grid(u.y.abs()),
      grid(u.z.abs()),
      grid(u.x),
      grid(u.y),
      grid(u.z),
      far.x,
      far.y,
      far.z,
    ]
  }
  let after = (a : Array[Double], b : Array[Double]) => {
    for i, x in a {
      if x != b[i] {
        return x > b[i]
      }
    }
    false
  }
  let out = []
  for axis in [@values.vec3_x, @values.vec3_y, @values.vec3_z] {
    let mut most = @double.neg_infinity
    for e in left {
      most = fmax(most, e.2.dot(axis).abs())
    }
    let mut best : (Int32, Array[Double])? = None
    for i, e in left {
      if e.2.dot(axis).abs() < most - 1.0e-9 {
        continue
      }
      let mine = key(e)
      let better = match best {
        None => true
        Some((_, theirs)) => after(mine, theirs)
      }
      if better {
        best = Some((i, mine))
      }
    }
    guard best is Some((i, _)) else { return None }
    let (edge, far, _) = left.remove(i)
    out.push((edge, far))
  }
  Some(out)
}

///|
/// The cut of the corner picked at `pick` (`cut`).
fn corner_cut(
  brep : @brep.Brep,
  pick : @values.Vec3,
  distances : Array[Double],
  reach : Double,
) -> CornerCut raise Failure {
  let mut vertex = -1
  let mut near = @double.infinity
  for i, v in brep.vertices {
    let d = (v.point - pick).len()
    if d < near {
      near = d
      vertex = i
    }
  }
  guard brep.vertices.get(vertex) is Some(v) && near <= reach else {
    raise vertex_refused("no vertex at \{spot_text(pick)}")
  }
  let at = v.point
  let edges = []
  let mut curved = false
  let mut count = 0
  for i, edge in brep.edges {
    let (a, b) = edge.vertices
    if a != vertex && b != vertex {
      continue
    }
    count += 1
    let far = brep.vertices.get(if a == vertex { b } else { a })
    if edge.curve is Line(..) && a != b && far is Some(far) {
      edges.push((i, far.point))
    } else {
      curved = true
    }
  }
  if count != 3 {
    raise vertex_refused(
      "the vertex at \{spot_text(at)} has \{count} edges: only a corner of three edges is chamfered",
    )
  }
  if curved {
    raise vertex_refused(
      "an edge at the vertex at \{spot_text(at)} is curved: only a corner of three straight edges is chamfered",
    )
  }
  let flat = () => {
    vertex_refused(
      "the edges at the vertex at \{spot_text(at)} lie in one plane: there is no corner to cut",
    )
  }
  guard corner_order(at, edges) is Some(ordered) else { raise flat() }
  let points = []
  for k, e in ordered {
    let (_, far) = e
    let d = distances[k]
    let length = (far - at).len()
    if d > length + length_round_tol(at, far, length) {
      raise vertex_refused(
        "the distance \{d} is longer than an edge at the vertex at \{spot_text(at)} (\{length} long)",
      )
    }
    points.push(
      if d >= length {
        far
      } else {
        at + (far - at).scale(d / length)
      },
    )
  }
  let det = (points[0] - at).dot((points[1] - at).cross(points[2] - at))
  // The edges in one plane, or two along one line: no corner to cut.
  if det.abs() <= 1.0e-9 * distances[0] * distances[1] * distances[2] {
    raise flat()
  }
  {
    vertex,
    at,
    edges: ordered.map(e => e.0),
    points,
    distances,
    volume: det.abs() / 6.0,
  }
}

///|
/// The cut of each picked corner, in order (`plan`).
fn corner_cuts(
  brep : @brep.Brep,
  picks : Array[@values.Vec3],
  distances : Array[Double],
  reach : Double,
) -> Array[CornerCut] raise Failure {
  let cuts : Array[CornerCut] = []
  for pick in picks {
    for d in distances {
      if !@values.is_finite(d) || d <= 0.0 {
        raise vertex_refused("the distance must be more than 0 (got \{d})")
      }
    }
    let made = corner_cut(brep, pick, distances, reach)
    if cuts.any(other => other.vertex == made.vertex) {
      raise vertex_refused(
        "the vertex at \{spot_text(made.at)} is picked twice",
      )
    }
    for other in cuts {
      for i, e in made.edges {
        guard other.edges.search_by(x => x == e) is Some(j) else { continue }
        let mine = made.distances[i]
        let theirs = other.distances[j]
        let length = (made.at - other.at).len()
        if mine + theirs > length + length_round_tol(made.at, other.at, length) {
          raise vertex_refused(
            "the cuts at the vertices at \{spot_text(other.at)} and \{spot_text(made.at)} overlap on the edge between them (\{theirs} + \{mine} exceeds its length \{length})",
          )
        }
      }
    }
    cuts.push(made)
  }
  cuts
}

///|
/// What cuts the corner off: a pyramid on the plane of the cut, twice the triangle's size about
/// its middle, its apex past the corner.
fn CornerCut::tool(self : CornerCut) -> @brep.Brep raise Failure {
  let p = self.points
  let mid = (p[0] + p[1] + p[2]).scale(1.0 / 3.0)
  let q = p.map(p => mid + (p - mid).scale(2.0))
  let apex = self.at + (self.at - mid).scale(0.5)
  // The base looks away from the corner.
  let turn = (q[1] - q[0]).cross(q[2] - q[0]).dot(apex - q[0]) > 0.0
  let q = if turn { [q[0], q[2], q[1]] } else { q }
  @extrude.polyhedron([
    [q[0], q[1], q[2]],
    [q[1], q[0], apex],
    [q[2], q[1], apex],
    [q[0], q[2], apex],
  ]) catch {
    e => raise extrude_failure(e)
  }
}

///|
fn CornerCut::refused(self : CornerCut, why : String) -> Failure {
  Invalid(
    "the operation failed: Vertex Chamfer: the corner cut through \{spot_text(self.points[0])} \{why}",
  )
}

///|
/// The body the picked corners are on (`vertex_chamfer_body`).
fn Run::corner_body(
  self : Run,
  f : Feature,
  picks : Array[@values.Vec3],
) -> Int32 raise Failure {
  if owner_of(f) is Some(name) {
    guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
    return i
  }
  if self.solids() == 0 {
    raise Invalid("there is no body")
  }
  if self.only_solid() is Some(only) {
    return only
  }
  let mut common = self.bodies.mapi((i, _) => i)
  let seen : Array[Int32] = []
  for p in picks {
    let far = self.bodies.map(b => {
      if b.is_mesh() {
        return @double.infinity
      }
      guard b.shape.brep is Some(brep) else {
        raise Failure::NotCovered("a corner that may be on `\{b.name}`,")
      }
      let mut d = @double.infinity
      for v in brep.vertices {
        d = fmin(d, (v.point - p).len())
      }
      d
    })
    let mut least = @double.infinity
    for d in far {
      least = fmin(least, d)
    }
    if least == @double.infinity {
      raise Invalid("Vertex Chamfer: no vertex at \{spot_text(p)}")
    }
    let hits = far
      .mapi((i, d) => (i, d))
      .filter(h => h.1 <= 2.0 * least + 1.0e-6)
      .map(h => h.0)
    common = common.filter(i => hits.contains(i))
    for i in hits {
      if !seen.contains(i) {
        seen.push(i)
      }
    }
  }
  let names = (which : Array[Int32]) => {
    which.map(i => self.bodies[i].name).join(", ")
  }
  match common {
    [only] => only
    [] =>
      raise Invalid(
        "Vertex Chamfer: the picked vertices belong to multiple bodies (\{names(seen)}); chamfer each body separately or specify `body`",
      )
    many =>
      raise Invalid(
        "Vertex Chamfer: ambiguous vertex pick matches multiple bodies (\{names(many)}); specify `body`",
      )
  }
}

///|
fn Run::vertex_chamfer_step(self : Run, f : Feature) -> Unit raise Failure {
  let d = self.length_of(f, "distance")
  let or_first = (name : String) => {
    if set_in(f.fields, name) is Some(_) {
      self.value_of(f.fields, name, Length)
    } else {
      d
    }
  }
  let distances = [d, or_first("distance2"), or_first("distance3")]
  let picks = points_of(f, "vertices")
  if picks.is_empty() {
    raise Invalid("Vertex Chamfer: pick a vertex")
  }
  let owner = self.corner_body(f, picks)
  let body = self.bodies[owner]
  let shape = body.shape
  guard shape.brep is Some(source) else {
    raise NotCovered("`\{body.name}`, which this step works on,")
  }
  let list = picks.map(vec_key).join(",")
  let sizes = distances.map(bits).join(",")
  let key = "vertex_chamfer|\{f.id}|\{shape.revision}|\{sizes}|\{list}\{self.naming_key(body.name)}"
  let made = self.one(key, () => {
    let reach = fmax(exact_size(source) * 1.0e-3, 1.0e-6)
    let cuts = corner_cuts(source, picks, distances, reach)
    let mut brep = source
    // What each face came from: a face of the body, or the edges of a corner.
    let mut from : Array[Array[(Int32, Int32)]] = source.faces.mapi((i, _) => {
      [(0, i)]
    })
    for cut in cuts {
      let tool = cut.tool()
      guard boolean_brep(brep, tool, Intersect) is Some((taken, _)) else {
        raise cut.refused("takes nothing away")
      }
      guard volume_of(taken) is Some(removed) else {
        raise NotCovered("measuring the corner cut off")
      }
      if (removed - cut.volume).abs() > 1.0e-6 * cut.volume + 1.0e-12 {
        raise cut.refused(
          "would not take away the corner's tetrahedron alone: only a convex corner of flat faces is chamfered",
        )
      }
      guard boolean_brep(brep, tool, Cut) is Some((left, origins)) else {
        raise cut.refused("takes the whole body away")
      }
      let before = from
      let edges = cut.edges.copy()
      edges.sort()
      from = origins.map(o => {
        let out = []
        for one in o {
          let more = if one.0 == 0 {
            before.get(one.1).unwrap_or([])
          } else {
            edges.map(e => (1, e))
          }
          for m in more {
            if !out.contains(m) {
              out.push(m)
            }
          }
        }
        out
      })
      brep = left
    }
    let blends = edge_names(source, shape.faces).mapi((i, name) => {
      (
        {
          name: "F\{f.id}:blend(\{name})",
          synonyms: [],
          aliases: [],
          verified: source.edges.get(i) is Some(edge) &&
          used_faces(edge).all(k => shape.faces.get(k) is Some(n) && n.verified),
          level: false,
        } : FaceName)
    })
    let left = brep
    let names = derived_names(
      from,
      [shape.faces, blends],
      adjacent_faces(left),
      () => face_middles(left),
      self.document.format >= 29,
      f.id,
    )
    Shape::new(Some(left), self.names_in(body.name, names))
  })
  self.change(owner, made)
}
