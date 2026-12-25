// `solidcore-tess/src/mesher/mod.rs` (`prepare`, `plan_with_stations`) and
// `solidcore-tess/src/lib.rs`: a body's display mesh. Every edge is divided once and both its
// faces read its nodes, so the mesh is closed by construction.

///|
/// A body's triangles. Neighbouring faces share their boundary's points by index, so a
/// closed body's mesh is closed; shading that breaks at an edge comes from the normals,
/// which are given per triangle corner.
#derive(Eq, @debug.Debug)
pub(all) struct BodyMesh {
  positions : Array[@values.Vec3]
  /// Unit normals out of the body: triangle `t`'s corners' are `3t`, `3t + 1`, `3t + 2`.
  normals : Array[@values.Vec3]
  /// Counter-clockwise seen from outside the body.
  triangles : Array[(Int32, Int32, Int32)]
  /// The record's face each triangle is on.
  face_of_triangle : Array[Int32]
  /// Every edge of the record as a polyline, by the edge's index.
  edges : Array[Array[@values.Vec3]]
}

///|
/// Whether each face's normal is its surface's natural normal, as the shell that uses it
/// says (a face no shell lists keeps its surface's).
fn forward_faces(b : @brep.Brep) -> Array[Bool] raise TessError {
  let forward = Array::make(b.faces.length(), true)
  for shell in b.shells {
    if shell is Faces(faces~, ..) {
      for f in faces {
        if f.face < 0 || f.face >= forward.length() {
          raise Invalid("a shell names face \{f.face}, which is not there")
        }
        forward[f.face] = f.forward
      }
    }
  }
  forward
}

///|
/// The body's indices all lead somewhere.
fn check_indices(b : @brep.Brep) -> Unit raise TessError {
  for ei, e in b.edges {
    for v in [e.vertices.0, e.vertices.1] {
      if v < 0 || v >= b.vertices.length() {
        raise Invalid("edge \{ei} names vertex \{v}, which is not there")
      }
    }
  }
  for fi, f in b.faces {
    for l in f.loops {
      if l is Edges(edges~) {
        for oe in edges {
          if oe.edge < 0 || oe.edge >= b.edges.length() {
            raise Invalid(
              "face \{fi} names edge \{oe.edge}, which is not there",
            )
          }
        }
      }
    }
  }
}

///|
/// The body's faces, edges and boundaries made ready to plan.
fn prepare(
  b : @brep.Brep,
  tol : Double,
  turn : Turn?,
) -> (Work, Array[(Double, @values.Vec2)]) raise TessError {
  check_indices(b)
  let rules = Rules::new(tol, body_extent(b), turn)
  let evals = []
  let maps = []
  for fi, f in b.faces {
    let (s, map) = eval_face(fi, f)
    evals.push(s)
    maps.push(map)
  }
  let edge_faces : Array[Array[Int32]] = Array::makei(b.edges.length(), _ => [])
  for ei, e in b.edges {
    for u in e.uses {
      if u.face < 0 || u.face >= b.faces.length() {
        raise Invalid("edge \{ei} names face \{u.face}, which is not there")
      }
      if !edge_faces[ei].contains(u.face) {
        edge_faces[ei].push(u.face)
      }
    }
  }
  let sizes = evals.map(s => face_size(s, rules))
  // A flat face asks for no size (infinite): an edge between flat faces is whole, one
  // beside a curved face takes the curved face's size, so both meet at the same nodes.
  let edge_h = edge_faces.map(fs => {
    if fs.is_empty() {
      rules.max_len
    } else {
      fs.fold(init=inf, (h, f) => h.fmin(sizes[f].0))
    }
  })
  let nodes = []
  for ei, h in edge_h {
    if edge_faces[ei].is_empty() {
      // An edge that bounds no face and can't be sampled is drawn as nothing; the body is
      // still meshed.
      nodes.push(
        sample_edge(b, ei, rules, h) catch {
          _ => { points: [], params: [], snapped: [], capped: None, }
        },
      )
    } else {
      nodes.push(sample_edge(b, ei, rules, h))
    }
  }
  let loops = b.faces.map(loop_edges)
  let gaps = keep_narrow_faces_open(b, loops, edge_h, rules, nodes)
  relax_crowded_faces(b, loops, edge_h, rules, gaps, nodes)
  split_thin_loops(b, loops, nodes)
  let work : Work = {
    b,
    rules,
    evals,
    maps,
    edge_faces,
    nodes,
    boundaries: Array::makei(b.faces.length(), _ => {
      loops: [],
      segments: [],
      reach: 0.0,
    }),
  }
  for fi in 0..<b.faces.length() {
    work.rebuild(fi)
  }
  (work, sizes)
}

///|
/// The body as triangles, as close to it as `spec` says.
pub fn tessellate(b : @brep.Brep, spec : Spec) -> BodyMesh raise TessError {
  let (work, plans, _) = plan_body(b, spec, false)
  assemble(work, plans, forward_faces(b))
}

///|
/// A face `draw` could not follow exactly: why, and whether it is in the picture all the same.
pub(all) struct RefusedFace {
  face : Int32
  why : String
  drawn : Bool
}

///|
/// The body as triangles for a picture: a face whose boundary crosses itself in its surface's
/// (u, v) is filled without the sides that cross, and one that can't be filled so either is left
/// out, where `tessellate` refuses the body. Not for a file or a measurement: beside such a face
/// the triangles need not meet.
pub fn draw(
  b : @brep.Brep,
  spec : Spec,
) -> (BodyMesh, Array[RefusedFace]) raise TessError {
  let (work, plans, refused) = plan_body(b, spec, true)
  let out = []
  for fi, why in refused {
    if why is Some(why) {
      out.push({ face: fi, why, drawn: plans[fi] is Some(_), })
    }
  }
  (assemble(work, plans, forward_faces(b)), out)
}

///|
/// Every face's plan, all of them on the same edge nodes, and why a face was refused; unless
/// `picture`, that is an error (`plan_or_fill_split` of the original).
fn plan_body(
  b : @brep.Brep,
  spec : Spec,
  picture : Bool,
) -> (Work, Array[FacePlan?], Array[String?]) raise TessError {
  let size = body_size(b)
  let (tol, turn) = tolerance_rules(spec.tolerance(size), size)
  let (work, sizes) = prepare(b, tol, turn)
  let everything = Array::makei(b.faces.length(), i => i)
  let named = (fi : Int32) => "face \{fi} (\{kind(b.faces[fi].surface)})"
  let refused : Array[String?] = Array::make(b.faces.length(), None)
  // Faces whose boundary still crosses itself after untangling.
  let tangled : Array[Bool] = Array::make(b.faces.length(), false)
  let untangled = (faces : Array[Int32]) => {
    for fi in faces {
      tangled[fi] = false
    }
    for fi in work.untangle(faces) {
      let why = "\{named(fi)}: boundary crosses itself: its edges run closer together than their chords can follow after \{MAX_UNTANGLE} refinements"
      if !picture {
        raise TessError::Failed(why)
      }
      refused[fi] = Some(why)
      tangled[fi] = true
    }
  }
  untangled(everything)
  let plans : Array[FacePlan?] = Array::make(b.faces.length(), None)
  let mut todo = everything
  // A face halves its turned sides in the first round only.
  for may_split in [true, false] {
    let split : Map[Int32, Array[Double]] = Map([])
    let again = []
    for fi in todo {
      let plan = (lenient : Bool) => {
        plan_face(
          named(fi),
          work.evals[fi],
          work.boundaries[fi],
          work.rules,
          sizes[fi],
          may_split,
          lenient~,
        )
      }
      let planned = if !tangled[fi] {
        Some(plan(false)) catch {
          Failed(why) if picture => {
            refused[fi] = Some(why)
            None
          }
          e => raise e
        }
      } else {
        None
      }
      let planned = match planned {
        None =>
          Some(plan(true)) catch {
            Failed(_) => None
            e => raise e
          }
        Some(_) => {
          refused[fi] = None
          planned
        }
      }
      match planned {
        None => plans[fi] = None
        Some(Planned(p)) => plans[fi] = Some(p)
        Some(Split(sides)) => {
          again.push(fi)
          for side in sides {
            if work.on_edge(fi, side) is Some((e, t)) {
              match split.get(e) {
                Some(ts) => ts.push(t)
                None => split[e] = [t]
              }
            }
          }
        }
      }
    }
    if again.is_empty() {
      break
    }
    let before = work.nodes.map(n => n.points)
    let moved = []
    for e, ts in split {
      if insert_nodes(b, e, work.nodes[e], ts, true) {
        moved.append(work.edge_faces[e])
      }
    }
    let moved = sorted_once(moved)
    for fi in moved {
      work.rebuild(fi)
    }
    untangled(moved)
    // Every face of an edge whose nodes changed is planned again.
    for e, n in work.nodes {
      if n.points != before[e] {
        again.append(work.edge_faces[e])
      }
    }
    todo = sorted_once(again)
  }
  (work, plans, refused)
}

///|
/// The edge of face `fi` one of whose segments is the boundary side `side` (its two end
/// nodes, either way round), and the parameter in the segment's middle. A side on no edge
/// (a pole's collapsed side, a seam cut's line) has none.
fn Work::on_edge(
  self : Work,
  fi : Int32,
  side : (@values.Vec3, @values.Vec3),
) -> (Int32, Double)? {
  for edges in loop_edges(self.b.faces[fi]) {
    for e in edges {
      let n = self.nodes[e]
      for k in 0..<n.segments() {
        let a = n.points[k]
        let b = n.points[k + 1]
        if (a == side.0 && b == side.1) || (a == side.1 && b == side.0) {
          return Some((e, n.params[k] + 0.5 * (n.params[k + 1] - n.params[k])))
        }
      }
    }
  }
  None
}

///|
/// The faces' triangles on one list of points, wound and shaded outwards.
fn assemble(
  work : Work,
  plans : Array[FacePlan?],
  forward : Array[Bool],
) -> BodyMesh {
  let positions = []
  let normals = []
  let triangles = []
  let face_of_triangle = []
  // Every boundary point once.
  let index : Map[(Double, Double, Double), Int32] = Map([])
  let shared = (p : @values.Vec3) => {
    let key = (p.x + 0.0, p.y + 0.0, p.z + 0.0)
    match index.get(key) {
      Some(i) => i
      None => {
        let i = positions.length()
        positions.push(p)
        index[key] = i
        i
      }
    }
  }
  for fi, plan in plans {
    guard plan is Some(plan) else { continue }
    let s = work.evals[fi]
    let reach = work.boundaries[fi].reach
    let sign = if forward[fi] { 1.0 } else { -1.0 }
    let ids = plan.pos.mapi((i, p) => {
      if i < plan.fixed {
        shared(p)
      } else {
        positions.push(p)
        positions.length() - 1
      }
    })
    let flat = match s {
      Plane(_, du, dv) => unit_normal(du, dv)
      _ => None
    }
    let poles = s.may_have_pole(reach)
    let shade : Array[@values.Vec3?] = Array::make(plan.uv.length(), None)
    // The normal at corner `k` of a triangle with the other corners `i` and `j`.
    let normal = (k : Int32, i : Int32, j : Int32) => {
      if flat is Some(n) {
        return n.scale(sign)
      }
      let q = plan.uv[k]
      if poles {
        for d in 0..<2 {
          if s.pole(q, d, reach) {
            return pole_normal(s, d, reach, q, plan.uv[i], plan.uv[j]).scale(
              sign,
            )
          }
        }
      }
      match shade[k] {
        Some(n) => n
        None => {
          let n = match s.eval(q) {
            Some((_, n)) => n.scale(sign)
            None => @values.vec3_z
          }
          shade[k] = Some(n)
          n
        }
      }
    }
    for t in plan.triangles {
      let (a, b, c) = if forward[fi] { t } else { (t.0, t.2, t.1) }
      triangles.push((ids[a], ids[b], ids[c]))
      face_of_triangle.push(fi)
      normals.push(normal(a, b, c))
      normals.push(normal(b, c, a))
      normals.push(normal(c, a, b))
    }
  }
  {
    positions,
    normals,
    triangles,
    face_of_triangle,
    edges: work.nodes.map(n => n.points),
  }
}

///|
/// How far from a pole, as a fraction of the way to the triangle's other corners, its
/// normal is taken.
const BESIDE_POLE : Double = 1.0e-6

///|
/// The normal of a triangle's corner `q` at a pole collapsed along `d`: the surface's at
/// the triangle's own point of the pole, where its other corners `a` and `b` lie along
/// `d`, a hair towards them. (`solidcore-tess/src/pole.rs`; the original takes the exact
/// limit there.)
fn pole_normal(
  s : EvalSurface,
  d : Int32,
  reach : Double,
  q : @values.Vec2,
  a : @values.Vec2,
  b : @values.Vec2,
) -> @values.Vec3 {
  let mut along = 0.0
  let mut across = 0.0
  let mut count = 0.0
  for p in [a, b] {
    if !s.pole(p, d, reach) {
      along += comp(p, d)
      across += comp(p, 1 - d)
      count += 1.0
    }
  }
  if count == 0.0 {
    return match s.eval(q) {
      Some((_, n)) => n
      None => @values.vec3_z
    }
  }
  let other = comp(q, 1 - d)
  let at = with_comp(
    with_comp(q, d, along / count),
    1 - d,
    other + (across / count - other) * BESIDE_POLE,
  )
  match s.eval(at) {
    Some((_, n)) => n
    None => @values.vec3_z
  }
}
