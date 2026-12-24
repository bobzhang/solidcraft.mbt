// Not a port: checks this engine's results against SolidCraft's own (reference_wbtest.mbt).

///|
priv enum Shape {
  /// The corner and the size.
  Block(Double, Double, Double, Double, Double, Double)
  /// The base's centre, the axis, the radius and the height.
  Rod(Double, Double, Double, Double, Double, Double, Double, Double)
  /// The centre and the radius.
  Ball(Double, Double, Double, Double)
  /// The base's centre, the axis, the radii at the base and the top, and the height.
  Taper(Double, Double, Double, Double, Double, Double, Double, Double, Double)
  /// The app extruded a sketch: a square and a circle.
  Sketched
  /// The app extruded a sketch on a tilted plane: a rectangle.
  Tilted
}

///|
priv struct Step {
  op : Op
  tool : Shape
  measured : (Double, Double)?
  shells : Int32
  vertices : Array[(Double, Double, Double)]
  edges : Array[(Int32, Int32, Double, Double, Double)]
  faces : Array[Array[Array[Int32]]]
}

///|
priv struct Case {
  name : String
  base : Shape
  steps : Array[Step]
}

///|
fn Shape::make(self : Shape) -> @brep.Brep raise {
  let v = @values.vec3
  match self {
    Block(x, y, z, a, b, c) => @primitives.make_box(v(x, y, z), v(a, b, c)).brep
    Rod(x, y, z, a, b, c, r, h) =>
      @primitives.make_cylinder(v(x, y, z), v(a, b, c), r, h).brep
    Ball(x, y, z, r) => @primitives.make_sphere(v(x, y, z), r).brep
    Taper(x, y, z, a, b, c, r0, r1, h) =>
      @primitives.make_cone(v(x, y, z), v(a, b, c), r0, r1, h).brep
    Sketched =>
      // the extrusion is a body of two pieces, its circle starting at +x
      compound([
        @primitives.make_box(v(4.0, 4.0, 4.0), v(8.0, 8.0, 6.0)).brep,
        moved(
          @primitives.make_cylinder(
            v(0.0, 0.0, 4.0),
            v(0.0, 0.0, 1.0),
            4.0,
            6.0,
          ),
          v(0.8178681931579774, -0.5754056122601739, 0.0),
          v(0.5754056122601739, 0.8178681931579774, 0.0),
          v(0.0, 0.0, 1.0),
          v(20.0, 10.0, 0.0),
        ),
      ]).brep
    Tilted =>
      moved(
        @primitives.make_box(v(-4.0, -5.0, 0.0), v(8.0, 10.0, 60.0)),
        v(0.8, 0.0, 0.6),
        v(0.0, 1.0, 0.0),
        v(-0.6, 0.0, 0.8),
        v(10.0, 10.0, -20.0),
      )
  }
}

///|
fn moved(
  s : @primitives.Solid,
  x : @values.Vec3,
  y : @values.Vec3,
  z : @values.Vec3,
  at : @values.Vec3,
) -> @brep.Brep raise {
  @primitives.transform(s, @geom.Matrix::of_axes(x, y, z, at)).brep
}

///|
priv suberror Differs {
  Differs(String)
}

///|
/// The largest distance between the reference's vertices and edge middles and the body's,
/// matched by place, or what differs in the topology.
fn Step::compare(self : Step, b : @brep.Brep) -> Double raise {
  let counts = "\{b.faces.length()}/\{b.edges.length()}/\{b.vertices.length()}"
  let want = "\{self.faces.length()}/\{self.edges.length()}/\{self.vertices.length()}"
  if counts != want {
    raise Differs("faces, edges, vertices \{counts}, not \{want}")
  }
  if b.shells.length() != self.shells {
    raise Differs("\{b.shells.length()} shells, not \{self.shells}")
  }
  let mut worst = 0.0
  let vertex = []
  for w in self.vertices {
    let p = @values.vec3(w.0, w.1, w.2)
    let mut best = -1
    let mut least = 1.0e-4
    for i, v in b.vertices {
      let d = v.point.dist(p)
      if d < least && !vertex.contains(i) {
        least = d
        best = i
      }
    }
    if best < 0 {
      raise Differs("no vertex at \{w.0}, \{w.1}, \{w.2}")
    }
    worst = dmax(worst, least)
    vertex.push(best)
  }
  let curves = b.edges.map(e => {
    let (crv, conv) = read_curve(e)
    if conv.is_empty() {
      (crv, e.interval.0, e.interval.1)
    } else {
      (crv, spans_angle(conv, e.interval.0), spans_angle(conv, e.interval.1))
    }
  })
  let edge = []
  for w in self.edges {
    let p = @values.vec3(w.2, w.3, w.4)
    let mut best = -1
    let mut least = 1.0e-4
    for i, e in b.edges {
      let (v0, v1) = (e.vertices.0, e.vertices.1)
      if !((v0 == vertex[w.0] && v1 == vertex[w.1]) ||
        (v1 == vertex[w.0] && v0 == vertex[w.1])) {
        continue
      }
      let (crv, t0, t1) = curves[i]
      let d = crv.nearest(p, t0, t1).1
      if d < least && !edge.contains(i) {
        least = d
        best = i
      }
    }
    if best < 0 {
      raise Differs("no edge through \{w.2}, \{w.3}, \{w.4}")
    }
    worst = dmax(worst, least)
    edge.push(best)
  }
  let key = (loops : Array[Array[Int32]]) => {
    let l = loops.map(l => {
      let l = l.copy()
      l.sort()
      l
    })
    l.sort()
    l
  }
  let have = b.faces.map(f => {
    key(
      f.loops.map(l => {
        match l {
          Edges(edges~) => edges.map(u => u.edge)
          Vertex(_) => []
        }
      }),
    )
  })
  for i, f in self.faces {
    let k = key(f.map(l => l.map(e => edge[e])))
    match have.search_by(x => x == k) {
      Some(at) => have.remove(at) |> ignore
      None => raise Differs("no face with the loops of face \{i}")
    }
  }
  worst
}

///|
fn close(a : Double, b : Double, rel : Double) -> Bool {
  (a - b).abs() <= rel * dmax(1.0, dmax(a.abs(), b.abs()))
}

///|
test "the app's own results: the same faces, edges, vertices, places and volumes" {
  let mut steps = 0
  for c in reference {
    let mut body = c.base.make()
    for i, s in c.steps {
      let what = "\{c.name} step \{i + 1}"
      let tool = s.tool.make()
      let r = boolean(body, tool, s.op)
      guard r.body is Some(b) else { fail("\{what}: nothing left") }
      // where a cut leaves two pieces the app's record is one of them
      let pieces = if c.name is ("split" | "tiltbox") {
        lumps(b).map(l => l.brep)
      } else {
        [b]
      }
      // the curves of two crossing cylinders are the app's own fit, good to 4e-6
      let fitted = c.name is ("cyx" | "cyxoff")
      let mut same = 0
      let mut why = ""
      for p in pieces {
        try s.compare(p) catch {
          Differs(e) => why = e
          e => raise e
        } noraise {
          gap =>
            if gap <= (if fitted { 4.0e-6 } else { 2.0e-13 }) {
              same += 1
              if s.measured is Some((volume, area)) {
                let (v, a) = measure(p)
                let rel = if fitted { 1.0e-9 } else { 1.0e-13 }
                assert_true(close(v, volume, rel), msg="\{what}: V \{v}")
                // the app's areas are good to about 1e-11, and to 3e-8 beside a fitted curve:
                // cyx has 1912.2037357140525 by quadrature, the app 1912.2037942572124
                let rel = if fitted { 4.0e-8 } else { 1.0e-10 }
                assert_true(close(a, area, rel), msg="\{what}: A \{a}")
              }
            } else {
              why = "\{gap} apart"
            }
        }
      }
      assert_true(same >= 1, msg="\{what}: \{why}")
      if pieces.length() > 1 {
        inspect(pieces.length(), content="2")
      }
      // the operation the other way leaves the rest
      let (v, _) = measure(b)
      let (va, _) = measure(body)
      let (vt, _) = measure(tool)
      let rest = match s.op {
        Difference => boolean(body, tool, Intersection)
        Intersection => boolean(body, tool, Difference)
        Union => boolean(body, tool, Intersection)
      }
      let w = if rest.body is Some(x) { measure(x).0 } else { 0.0 }
      let whole = if s.op is Union { va + vt } else { va }
      assert_true(close(v + w, whole, 1.0e-9), msg="\{what}: identity")
      // every face comes from somewhere
      assert_eq(r.origins.length(), b.faces.length())
      for o in r.origins {
        assert_false(o.faces.is_empty())
      }
      body = b
      steps += 1
    }
  }
  inspect(steps, content="40")
}
