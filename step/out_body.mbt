// Ported from solidcore/crates/solidcore-step/src/write/topology.rs (its second half): a record
// as ISO 10303-42 topology. Each bounded material region becomes a MANIFOLD_SOLID_BREP, or a
// BREP_WITH_VOIDS when voids lie inside it; the open shells become one
// SHELL_BASED_SURFACE_MODEL. Each EDGE_CURVE runs on its exact curve from its start to its end;
// an edge that one or two faces use carries the pcurves of its uses, but for faces that are
// written as the cylinder, cone, sphere or torus they are.

///|
/// Points of each pcurve that the loops' areas in (u, v) are taken over.
const AREA_SAMPLES : Int32 = 16

///|
/// Spans of a sphere's seam its points are taken between.
const MERIDIAN_SAMPLES : Int32 = 8

///|
/// A solid of a record: the outer shell of a material region and those of the voids in it.
priv struct SolidShells {
  outer : Int32
  voids : Array[Int32]
}

///|
/// How a record's shells make up a file's items.
priv struct Layout {
  solids : Array[SolidShells]
  /// The open shells.
  sheets : Array[Int32]
  /// The closed shells round a void that no material holds.
  closed_sheets : Array[Int32]
}

///|
fn layout(b : @brep.Brep) -> Layout raise StepError {
  let n = b.shells.length()
  // The bounded region each closed shell is the outer shell of.
  let outer_of : Array[Int32] = Array::make(n, -1)
  for i, region in b.regions {
    if i > 0 && region.shells is [s, ..] && s >= 0 && s < n {
      outer_of[s] = i
    }
  }
  let out = { solids: [], sheets: [], closed_sheets: [], }
  let used = Array::make(n, false)
  for i, region in b.regions {
    if i == 0 || region.void_ {
      continue
    }
    guard region.shells is [outer, .. inner] else { continue }
    let voids = []
    for shell in inner {
      match outer_of.get(shell) {
        Some(v) if v > 0 =>
          if b.regions[v].void_ {
            used[shell] = true
            voids.push(shell)
          } else {
            raise unsupported("material regions that meet across a shell")
          }
        // An open shell inside the material: one of the sheets.
        _ => ()
      }
    }
    out.solids.push({ outer, voids, })
  }
  for i, shell in b.shells {
    match shell {
      Faces(..) => {
        let r = outer_of[i]
        if r < 0 {
          out.sheets.push(i)
        } else if b.regions[r].void_ && !used[i] {
          out.closed_sheets.push(i)
        }
      }
      Wire(..) | Vertex(..) => raise unsupported("wire and vertex shells")
    }
  }
  out
}

///|
/// The body with each face that is held as a rational net, or as a round of an exact class,
/// labelled as the cylinder, cone, sphere or torus that net is.
fn analytic_rounds(b : @brep.Brep) -> @brep.Brep {
  let faces = b.faces.map(face => {
    let form = match (face.surface, face.nurbs) {
      (RationalSpline(..), None) => face.surface
      (Blend(definition={ "exact_round": _, .. }), Some(n)) => n
      _ => return face
    }
    guard Net::of(form) is Some(net) &&
      net.recognised(b.tolerance) is Some(surface) else {
      return face
    }
    { ..face, surface, nurbs: Some(form), }
  })
  { ..b, faces, }
}

///|
/// The entities a record became.
priv struct Written {
  solids : Array[Int32]
  sheets : Array[Int32]
  closed_sheets : Array[Int32]
  /// The ADVANCED_FACEs of each record face: none where no shell lists it, one for each turn of
  /// a thread's.
  faces : Array[Array[Int32]]
}

///|
priv struct BodyWriter {
  w : Writer
  b : @brep.Brep
  /// How many edges end at each vertex, and vertex loops are at it.
  met : Array[Int32]
  surfaces : Array[(StepSurface, Affine2)?]
  surface_ids : Array[Int32]
  vertices : Array[Int32]
  edges : Array[Int32]
  /// Each face's entity and the side it was written with (true: the natural normal).
  faces : Array[(Int32, Bool)?]
}

///|
/// Item `i`, or a refusal naming what isn't there.
fn[T] item(items : Array[T], i : Int32, what : String) -> T raise StepError {
  match items.get(i) {
    Some(x) => x
    None => raise Refused("\{what} \{i}: no such \{what}")
  }
}

///|
/// The body's solids and sheets, each named `name`.
fn Writer::body(
  self : Writer,
  record : @brep.Brep,
  name : String,
) -> Written raise StepError {
  let (b, became) = at_each_turn(analytic_rounds(without_empty_spans(record)))
  let layout = layout(b)
  let met = Array::make(b.vertices.length(), 0)
  let meet = (v : Int32) => if v >= 0 && v < met.length() { met[v] += 1 }
  for e in b.edges {
    meet(e.vertices.0)
    meet(e.vertices.1)
  }
  for f in b.faces {
    for l in f.loops {
      if l is Vertex(vertex~) {
        meet(vertex)
      }
    }
  }
  let w = {
    w: self,
    b,
    met,
    surfaces: Array::make(b.faces.length(), None),
    surface_ids: Array::make(b.faces.length(), 0),
    vertices: Array::make(b.vertices.length(), 0),
    edges: Array::make(b.edges.length(), 0),
    faces: Array::make(b.faces.length(), None),
  }
  let solids = []
  for solid in layout.solids {
    let shell = w.shell(solid.outer, true)
    let voids = []
    for v in solid.voids {
      let inner = w.shell(v, true)
      voids.push(
        self.add_distinct("ORIENTED_CLOSED_SHELL", [
          unnamed,
          Derived,
          Ref(inner),
          boolean(true),
        ]),
      )
    }
    solids.push(
      if voids.is_empty() {
        self.add_distinct("MANIFOLD_SOLID_BREP", [Text(name), Ref(shell)])
      } else {
        self.add_distinct("BREP_WITH_VOIDS", [
          Text(name),
          Ref(shell),
          refs(voids),
        ])
      },
    )
  }
  let model = (shells : Array[Int32], closed : Bool) => {
    if shells.is_empty() {
      return []
    }
    let ids = shells.map(s => w.shell(s, closed))
    [self.add_distinct("SHELL_BASED_SURFACE_MODEL", [Text(name), refs(ids)])]
  }
  let sheets = model(layout.sheets, false)
  let closed_sheets = model(layout.closed_sheets, true)
  let faces = became.map(own => {
    own.filter_map(f => w.faces[f].map(written => written.0))
  })
  { solids, sheets, closed_sheets, faces, }
}

///|
/// Face `f`'s STEP surface and how its parameters map onto it.
fn BodyWriter::surface(
  self : BodyWriter,
  f : Int32,
) -> (StepSurface, Affine2) raise StepError {
  let face = item(self.b.faces, f, "face")
  if self.surfaces[f] is Some(s) {
    return s
  }
  let of = (s : @brep.Surface) => {
    step_surface(s) catch {
      Refused(m) => raise Refused("face \{f}: \{m}")
      NotCovered(m) => raise NotCovered("face \{f}: \{m}")
    }
  }
  let s = if as_form(face, self.b.tolerance) {
    (of(face.parameters()).0, same_parameters)
  } else {
    let (s, map) = of(face.surface)
    let map = match face.nurbs {
      // Written with no pcurves (STEP's are in the angle): only which way its normal points
      // carries over.
      Some(n) =>
        match form_map(face.surface, n, face.domain, map) {
          Some(m) => m
          None => raise Refused("face \{f}: its NURBS form has no normal")
        }
      None =>
        if face.surface is Torus(tube_start~, ..) && tube_start != 0.0 {
          raise Refused(
            "face \{f}: a torus with a tube start and no NURBS form",
          )
        } else {
          map
        }
    }
    (s, map)
  }
  self.surfaces[f] = Some(s)
  s
}

///|
fn BodyWriter::surface_id(
  self : BodyWriter,
  f : Int32,
) -> Int32 raise StepError {
  let (s, _) = self.surface(f)
  if self.surface_ids[f] == 0 {
    self.surface_ids[f] = self.w.surface(s, self.b.tolerance)
  }
  self.surface_ids[f]
}

///|
fn BodyWriter::vertex(self : BodyWriter, v : Int32) -> Int32 raise StepError {
  let vertex = item(self.b.vertices, v, "vertex")
  if self.vertices[v] == 0 {
    let p = self.w.point(vertex.point)
    self.vertices[v] = self.w.add_distinct("VERTEX_POINT", [unnamed, Ref(p)])
  }
  self.vertices[v]
}

///|
fn BodyWriter::edge(self : BodyWriter, e : Int32) -> Int32 raise StepError {
  let edge = item(self.b.edges, e, "edge")
  if self.edges[e] == 0 {
    let start = self.vertex(edge.vertices.0)
    let end = self.vertex(edge.vertices.1)
    let geometry = self.edge_geometry(edge) catch {
      Refused(m) => raise Refused("edge \{e}: \{m}")
      NotCovered(m) => raise NotCovered("edge \{e}: \{m}")
    }
    self.edges[e] = self.w.add_distinct("EDGE_CURVE", [
      unnamed,
      Ref(start),
      Ref(end),
      Ref(geometry),
      boolean(true),
    ])
  }
  self.edges[e]
}

///|
/// The edge's curve, with the pcurves of its uses when it has one or two (a SURFACE_CURVE
/// holds at most two).
fn BodyWriter::edge_geometry(
  self : BodyWriter,
  edge : @brep.Edge,
) -> Int32 raise StepError {
  let (curve, _) = step_curve(edge.curve)
  let tolerance = self.b.tolerance
  if edge.uses.length() > 2 ||
    (
      self.w.brief &&
      curve is Line(_) &&
      edge.uses.all(u => self.surface(u.face).0 is Plane(_))
    ) {
    return self.w.curve(curve, tolerance)
  }
  let pcurves = []
  for u in edge.uses {
    let face = item(self.b.faces, u.face, "face")
    if face.nurbs is Some(_) && !as_form(face, tolerance) {
      continue
    }
    guard face.loops.get(u.loop_) is Some(Edges(edges~)) else {
      raise Refused("face \{u.face}: loop \{u.loop_} is no edge loop")
    }
    guard edges.get(u.position) is Some(used) else {
      raise Refused("face \{u.face}: no use at \{u.position}")
    }
    pcurves.push((u.face, used.pcurve, self.surface(u.face).1))
  }
  if pcurves.is_empty() {
    return self.w.curve(curve, tolerance)
  }
  let seam = pcurves.length() == 2 && edge.uses is [a, b] && a.face == b.face
  let curve_3d = self.w.curve(curve, tolerance)
  let associated = pcurves.map(p => {
    let (f, c, map) = p
    let surface = self.surface_id(f)
    let (knots, points, weights) = match c {
      Spline(knots~, points~) => (knots, points, None)
      RationalSpline(knots~, homogeneous~) => {
        let points = []
        let weights = []
        for h in homogeneous {
          guard h.z > 0.0 else {
            raise Refused("a pcurve with a non-positive rational weight")
          }
          points.push(@values.vec2(h.x / h.z, h.y / h.z))
          weights.push(h.z)
        }
        (knots, points, Some(weights))
      }
    }
    self.w.pcurve(surface, knots, points.map(p => map.apply(p)), weights)
  })
  self.w.add(if seam { "SEAM_CURVE" } else { "SURFACE_CURVE" }, [
    unnamed,
    Ref(curve_3d),
    refs(associated),
    Enum("CURVE_3D"),
  ])
}

///|
/// The vertex at a pole of a sphere whose face's only loop is its seam, run out and back: no
/// edge of the solid, so a VERTEX_LOOP is written for it. `None` for any other loops, and
/// unless the edge is this loop's alone, nothing else meets its ends and it is a meridian.
fn BodyWriter::sphere_pole(
  self : BodyWriter,
  surface : StepSurface,
  loops : Array[@brep.Loop],
) -> Int32? {
  guard surface is Sphere(at~, radius~) &&
    loops is [Edges(edges=[first, second])] &&
    first.edge == second.edge &&
    first.forward != second.forward &&
    self.b.edges.get(first.edge) is Some(edge) else {
    return None
  }
  let (a, z) = edge.vertices
  guard edge.uses.length() == 2 &&
    self.met.get(a) == Some(1) &&
    self.met.get(z) == Some(1) &&
    unit_or(at.axis) is Some(axis) else {
    return None
  }
  let own = self.b.tolerance
  let near_pole = (v : Int32, side : Double) => {
    let v = self.b.vertices[v]
    (v.point - at.origin - axis.scale(side * radius)).len() <=
    fmax(v.tolerance, own)
  }
  let pole = if near_pole(a, 1.0) && near_pole(z, -1.0) {
    a
  } else if near_pole(z, 1.0) && near_pole(a, -1.0) {
    z
  } else {
    return None
  }
  // A meridian: every point of it in one half plane from the axis.
  let curve = CurveEval::of(edge.parameters())
  let (t0, t1) = edge.interval
  let from_axis = (k : Int32) => {
    let t = t0 + (t1 - t0) * k.to_double() / MERIDIAN_SAMPLES.to_double()
    match curve.point(t) {
      Some(p) => {
        let d = p - at.origin
        Some(d - axis.scale(d.dot(axis)))
      }
      None => None
    }
  }
  guard from_axis(MERIDIAN_SAMPLES / 2) is Some(middle) &&
    unit_or(middle) is Some(out) else {
    return None
  }
  let tol = fmax(edge.tolerance, own)
  for k in 0..<(MERIDIAN_SAMPLES + 1) {
    guard from_axis(k) is Some(d) &&
      d.dot(out) >= -tol &&
      (d - out.scale(d.dot(out))).len() <= tol else {
      return None
    }
  }
  Some(pole)
}

///|
fn BodyWriter::vertex_loop(
  self : BodyWriter,
  v : Int32,
) -> Int32 raise StepError {
  let v = self.vertex(v)
  self.w.add_distinct("VERTEX_LOOP", [unnamed, Ref(v)])
}

///|
/// The face as a shell uses it, `side` true where its normal there is its surface's natural
/// normal: its ADVANCED_FACE, or an ORIENTED_FACE of the other side of it.
fn BodyWriter::face(
  self : BodyWriter,
  f : Int32,
  side : Bool,
) -> Int32 raise StepError {
  let face = item(self.b.faces, f, "face")
  if self.faces[f] is Some((id, written)) {
    return if written == side {
      id
    } else {
      self.w.add_distinct("ORIENTED_FACE", [
        unnamed,
        Derived,
        Ref(id),
        boolean(false),
      ])
    }
  }
  let (surface, map) = self.surface(f)
  let geometry = self.surface_id(f)
  let outer = outer_loop(self.b, face)
  let bounds = []
  for li, l in face.loops {
    if self.sphere_pole(surface, face.loops) is Some(pole) {
      // No outer bound: that one separates the face's inside from its outside, which a
      // point does not.
      let lp = self.vertex_loop(pole)
      bounds.push(
        self.w.add_distinct("FACE_BOUND", [unnamed, Ref(lp), boolean(true)]),
      )
      continue
    }
    let lp = match l {
      Edges(edges~) => {
        // Counter-clockwise about the side's normal: the record's order on the natural side,
        // reversed on the other.
        let oriented = []
        let n = edges.length()
        for k in 0..<n {
          let u = edges[if side { k } else { n - 1 - k }]
          let e = self.edge(u.edge)
          oriented.push(
            self.w.add_distinct("ORIENTED_EDGE", [
              unnamed,
              Derived,
              Derived,
              Ref(e),
              boolean(u.forward == side),
            ]),
          )
        }
        self.w.add_distinct("EDGE_LOOP", [unnamed, refs(oriented)])
      }
      Vertex(vertex~) => self.vertex_loop(vertex)
    }
    let kind = if outer == Some(li) { "FACE_OUTER_BOUND" } else { "FACE_BOUND" }
    bounds.push(self.w.add_distinct(kind, [unnamed, Ref(lp), boolean(true)]))
  }
  let id = self.w.add_distinct("ADVANCED_FACE", [
    unnamed,
    refs(bounds),
    Ref(geometry),
    boolean(side == map.keeps_normal()),
  ])
  self.faces[f] = Some((id, side))
  id
}

///|
/// A face shell: CLOSED_SHELL when it bounds a region, else OPEN_SHELL.
fn BodyWriter::shell(
  self : BodyWriter,
  s : Int32,
  closed : Bool,
) -> Int32 raise StepError {
  guard item(self.b.shells, s, "shell") is Faces(faces~, wires~) else {
    raise Refused("shell \{s}: not a face shell")
  }
  if !wires.is_empty() {
    raise unsupported("wire edges inside a face shell")
  }
  let ids = faces.map(f => self.face(f.face, f.forward))
  self.w.add_distinct(if closed { "CLOSED_SHELL" } else { "OPEN_SHELL" }, [
    unnamed,
    refs(ids),
  ])
}

///|
/// The one loop of a face whose pcurves run counter-clockwise in (u, v); `None` when no single
/// one does.
fn outer_loop(b : @brep.Brep, face : @brep.Face) -> Int32? {
  let mut found = None
  for li, l in face.loops {
    guard l is Edges(edges~) else { continue }
    let ring = []
    for u in edges {
      guard b.edges.get(u.edge) is Some(e) else { return None }
      let (t0, t1) = e.interval
      let (knots, ctrl) = pcurve_points(u.pcurve)
      for k in 0..<AREA_SAMPLES {
        let f = k.to_double() / AREA_SAMPLES.to_double()
        let t = if u.forward { t0 + (t1 - t0) * f } else { t1 - (t1 - t0) * f }
        guard spline_point(knots, ctrl, t) is Some(p) else { return None }
        ring.push(@values.vec2(p.x, p.y))
      }
    }
    if signed_area(ring) > 0.0 {
      if found is Some(_) {
        return None
      }
      found = Some(li)
    }
  }
  found
}

///|
/// The signed area of a closed polygon: positive counter-clockwise.
fn signed_area(ring : Array[Vec2]) -> Double {
  let n = ring.length()
  let mut sum = 0.0
  for i in 0..<n {
    let (p, q) = (ring[i], ring[(i + 1) % n])
    sum += p.x * q.y - q.x * p.y
  }
  0.5 * sum
}
