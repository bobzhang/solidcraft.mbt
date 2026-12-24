// New in this port: how the tests compare a made body with the body SolidCraft made.

///|
fn record(packed : String) -> @brep.Brep raise {
  let bytes = @zip.inflate(@base64.decode(packed)[:], 100000000)
  @brep.Brep::parse(@utf8.decode(bytes))
}

///|
/// The largest distances between two bodies of the same topology.
priv struct Apart {
  mut vertices : Double
  mut edges : Double
  mut faces : Double
  mut pcurves : Double
  mut tolerances : Double
  mut intervals : Double
  /// Records that are equal bit for bit, of all vertices, edges and faces.
  mut equal : Int32
  mut all : Int32
}

///|
fn Apart::show(self : Apart) -> String {
  "vertices \{self.vertices} edges \{self.edges} faces \{self.faces} pcurves \{self.pcurves} tolerances \{self.tolerances} intervals \{self.intervals} equal \{self.equal}/\{self.all}"
}

///|
/// Compares, or fails with the first difference in topology.
fn apart(
  made : @brep.Brep,
  want : @brep.Brep,
  by~ : @values.Vec3 = @values.vec3_zero,
) -> Apart raise {
  let d = {
    vertices: 0.0,
    edges: 0.0,
    faces: 0.0,
    pcurves: 0.0,
    tolerances: 0.0,
    intervals: 0.0,
    equal: 0,
    all: 0,
  }
  guard made.regions == want.regions else {
    fail("regions \{@debug.to_string(made.regions)}")
  }
  guard made.shells == want.shells else {
    fail(
      "shells \{@debug.to_string(made.shells)} want \{@debug.to_string(want.shells)}",
    )
  }
  let loops = (b : @brep.Brep) => {
    b.faces.map(f => {
      f.loops.map(l => {
        match l {
          Edges(edges~) => edges.map(q => (q.edge, q.forward))
          Vertex(vertex~) => [(vertex, true)]
        }
      })
    })
  }
  let a = loops(made)
  let b = loops(want)
  guard a.length() == b.length() else {
    fail("\{a.length()} faces, want \{b.length()}")
  }
  for i in 0..<a.length() {
    guard a[i] == b[i] else {
      fail(
        "face \{i} loops \{@debug.to_string(a[i])} want \{@debug.to_string(b[i])}",
      )
    }
  }
  guard made.edges.length() == want.edges.length() &&
    made.vertices.length() == want.vertices.length() else {
    fail("edge or vertex count")
  }
  let tally = (same : Bool) => {
    d.all += 1
    if same {
      d.equal += 1
    }
  }
  for i, v in made.vertices {
    let w = want.vertices[i]
    d.vertices = fmax(d.vertices, (v.point + by - w.point).len())
    d.tolerances = fmax(d.tolerances, (v.tolerance - w.tolerance).abs())
    tally(v == w)
  }
  for i, e in made.edges {
    let w = want.edges[i]
    guard e.vertices == w.vertices else {
      fail(
        "edge \{i} vertices \{e.vertices.0} \{e.vertices.1} want \{w.vertices.0} \{w.vertices.1}",
      )
    }
    guard e.uses == w.uses else {
      fail(
        "edge \{i} uses \{@debug.to_string(e.uses)} want \{@debug.to_string(w.uses)}",
      )
    }
    d.tolerances = fmax(d.tolerances, (e.tolerance - w.tolerance).abs())
    d.intervals = fmax(d.intervals, (e.interval.0 - w.interval.0).abs())
    d.intervals = fmax(d.intervals, (e.interval.1 - w.interval.1).abs())
    tally(e == w)
    for k in 0..<=10 {
      let s = k.to_double() / 10.0
      let t = e.interval.0 + (e.interval.1 - e.interval.0) * s
      let u = w.interval.0 + (w.interval.1 - w.interval.0) * s
      let (p, _) = curve_at(e.parameters(), t)
      let (q, _) = curve_at(w.parameters(), u)
      d.edges = fmax(d.edges, (p + by - q).len())
      let (p, _) = curve_at(e.curve, t) catch { _ => (q - by, q) }
      if e.nurbs is None {
        d.edges = fmax(d.edges, (p + by - q).len())
      }
    }
  }
  for i, f in made.faces {
    let w = want.faces[i]
    tally(f == w)
    let same_kind = match (f.surface, w.surface) {
      (Plane(..), Plane(..))
      | (Cylinder(..), Cylinder(..))
      | (Cone(..), Cone(..))
      | (BallPatch(..), BallPatch(..))
      | (Torus(..), Torus(..))
      | (Blend(_), Blend(_))
      | (Sweep(_), Sweep(_))
      | (RationalSpline(..), RationalSpline(..))
      | (Spline(..), Spline(..)) => true
      _ => false
    }
    guard same_kind else { fail("face \{i} has another kind of surface") }
    let ((u0, u1), (v0, v1)) = f.domain
    let ((a0, a1), (b0, b1)) = w.domain
    for k in [u0 - a0, u1 - a1, v0 - b0, v1 - b1] {
      d.intervals = fmax(d.intervals, k.abs())
    }
    for j in 0..<=8 {
      for k in 0..<=8 {
        let s = j.to_double() / 8.0
        let t = k.to_double() / 8.0
        let (p, _, _) = surface_at(
          f.parameters(),
          u0 + (u1 - u0) * s,
          v0 + (v1 - v0) * t,
        )
        let (q, _, _) = surface_at(
          w.parameters(),
          a0 + (a1 - a0) * s,
          b0 + (b1 - b0) * t,
        )
        d.faces = fmax(d.faces, (p + by - q).len())
      }
    }
    for li, l in f.loops {
      guard l is Edges(edges=mine) && w.loops[li] is Edges(edges=theirs) else {
        fail("a point loop")
      }
      for j, q in mine {
        let e = made.edges[q.edge]
        let g = want.edges[q.edge]
        for k in 0..<=6 {
          let s = k.to_double() / 6.0
          let (p, _) = pcurve_at(
            q.pcurve,
            e.interval.0 + (e.interval.1 - e.interval.0) * s,
          )
          let (r, _) = pcurve_at(
            theirs[j].pcurve,
            g.interval.0 + (g.interval.1 - g.interval.0) * s,
          )
          d.pcurves = fmax(d.pcurves, @det.hypot(p.x - r.x, p.y - r.y))
        }
      }
    }
  }
  d
}

///|
fn close(a : Double, b : Double, within : Double) -> Bool {
  (a - b).abs() <= within * b.abs()
}

///|
/// The body with its faces taken in another order and some loops started elsewhere, for the few
/// references whose order this port doesn't reproduce.
fn arranged(
  made : Dressed,
  order : Array[Int32],
  turns : Array[(Int32, Int32)],
) -> Dressed raise {
  let draft = Draft::of(made.body)
  for t in turns {
    let f = draft.faces[t.0]
    draft.faces[t.0] = { ..f, loops: f.loops.map(l => rotated(l, t.1)), }
  }
  draft.reordered(order).finish()
}
