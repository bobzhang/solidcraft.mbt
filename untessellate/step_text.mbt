// The solid as the text of a STEP file, which step/ reads: that way it is built and checked like
// any imported part. As solid_from_faces in SolidCraft's crates/kernel-solidcore does.

///|
priv struct Entities {
  text : StringBuilder
  mut last : Int32
}

///|
fn Entities::add(self : Entities, entity : String) -> Int32 {
  self.last += 1
  self.text.write_string("#\{self.last}=\{entity};\n")
  self.last
}

///|
fn real(x : Double) -> String {
  let text = x.to_string()
  if text.contains(".") {
    return text
  }
  match text.find("e") {
    Some(i) => "\{text[:i]}.\{text[i:]}"
    None => "\{text}."
  }
}

///|
fn triple(v : Vec3) -> String {
  "('',(\{real(v.x)},\{real(v.y)},\{real(v.z)}))"
}

///|
fn refs(ids : Array[Int32]) -> String {
  ids.map(id => "#\{id}").join(",")
}

///|
fn flag(on : Bool) -> String {
  if on {
    ".T."
  } else {
    ".F."
  }
}

///|
fn Entities::point(self : Entities, p : Vec3) -> Int32 {
  self.add("CARTESIAN_POINT\{triple(p)}")
}

///|
fn Entities::direction(self : Entities, d : Vec3) -> Int32 {
  self.add("DIRECTION\{triple(d)}")
}

///|
fn Entities::frame(self : Entities, f : Frame) -> Int32 {
  let at = self.point(f.origin)
  let axis = self.direction(f.axis)
  let toward = self.direction(f.toward)
  self.add("AXIS2_PLACEMENT_3D('',#\{at},#\{axis},#\{toward})")
}

///|
fn Entities::curve(self : Entities, curve : EdgeCurve) -> Int32 {
  match curve {
    Line(origin~, dir~, length~) => {
      let at = self.point(origin)
      let way = self.direction(dir)
      let along = self.add("VECTOR('',#\{way},\{real(length)})")
      self.add("LINE('',#\{at},#\{along})")
    }
    Circle(frame~, radius~) =>
      self.add("CIRCLE('',#\{self.frame(frame)},\{real(radius)})")
    Spline(degree~, control~, knots~) => {
      let points = control.map(p => self.point(p))
      let each : Array[Double] = []
      let times : Array[Int32] = []
      for k in knots {
        if each.length() > 0 && each[each.length() - 1] == k {
          times[times.length() - 1] += 1
        } else {
          each.push(k)
          times.push(1)
        }
      }
      let times = times.map(n => "\{n}").join(",")
      let each = each.map(real).join(",")
      self.add(
        "B_SPLINE_CURVE_WITH_KNOTS('',\{degree},(\{refs(points)}),.UNSPECIFIED.,.F.,.F.,(\{times}),(\{each}),.UNSPECIFIED.)",
      )
    }
  }
}

///|
fn Entities::surface(self : Entities, f : BrepFace) -> Int32 {
  let at = self.frame(f.frame)
  let r = real(f.radius)
  self.add(
    match f.surface {
      Plane(..) => "PLANE('',#\{at})"
      Cylinder(..) => "CYLINDRICAL_SURFACE('',#\{at},\{r})"
      Cone(half_angle~, ..) =>
        "CONICAL_SURFACE('',#\{at},\{r},\{real(half_angle)})"
      Sphere(..) => "SPHERICAL_SURFACE('',#\{at},\{r})"
      Torus(minor~, ..) => "TOROIDAL_SURFACE('',#\{at},\{r},\{real(minor)})"
    },
  )
}

///|
fn Brep::step_text(self : Brep) -> String {
  let e = { text: StringBuilder(), last: 0, }
  e.text.write_string(
    "ISO-10303-21;\nHEADER;\nFILE_DESCRIPTION((''),'2;1');\nFILE_NAME('','',(''),(''),'','','');\nFILE_SCHEMA(('AUTOMOTIVE_DESIGN { 1 0 10303 214 1 1 1 1 }'));\nENDSEC;\nDATA;\n",
  )
  let app = e.add("APPLICATION_CONTEXT('automotive design')")
  let of = e.add("PRODUCT_CONTEXT('',#\{app},'mechanical')")
  let design = e.add(
    "PRODUCT_DEFINITION_CONTEXT('part definition',#\{app},'design')",
  )
  let product = e.add("PRODUCT('Solid','Solid','',(#\{of}))")
  let formation = e.add("PRODUCT_DEFINITION_FORMATION('','',#\{product})")
  let definition = e.add(
    "PRODUCT_DEFINITION('design','',#\{formation},#\{design})",
  )
  let shape = e.add("PRODUCT_DEFINITION_SHAPE('','',#\{definition})")
  let mm = e.add("(LENGTH_UNIT()NAMED_UNIT(*)SI_UNIT(.MILLI.,.METRE.))")
  let radian = e.add("(NAMED_UNIT(*)PLANE_ANGLE_UNIT()SI_UNIT($,.RADIAN.))")
  let steradian = e.add(
    "(NAMED_UNIT(*)SI_UNIT($,.STERADIAN.)SOLID_ANGLE_UNIT())",
  )
  let accuracy = e.add(
    "UNCERTAINTY_MEASURE_WITH_UNIT(LENGTH_MEASURE(\{real(self.tolerance)}),#\{mm},'distance_accuracy_value','')",
  )
  let context = e.add(
    "(GEOMETRIC_REPRESENTATION_CONTEXT(3)GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT((#\{accuracy}))GLOBAL_UNIT_ASSIGNED_CONTEXT((#\{mm},#\{radian},#\{steradian}))REPRESENTATION_CONTEXT('3D','3D'))",
  )
  let vertices = self.vertices.map(p => e.add("VERTEX_POINT('',#\{e.point(p)})"))
  let edges = self.edges.map(edge => {
    let curve = e.curve(edge.curve)
    e.add(
      "EDGE_CURVE('',#\{vertices[edge.start]},#\{vertices[edge.end]},#\{curve},.T.)",
    )
  })
  let faces = self.faces.map(f => {
    let surface = e.surface(f)
    let bounds = f.loops.map(sides => {
      let sides = sides.map(s => {
        e.add("ORIENTED_EDGE('',*,*,#\{edges[s.0]},\{flag(s.1)})")
      })
      let ring = e.add("EDGE_LOOP('',(\{refs(sides)}))")
      e.add("FACE_BOUND('',#\{ring},.T.)")
    })
    e.add("ADVANCED_FACE('',(\{refs(bounds)}),#\{surface},\{flag(f.outward)})")
  })
  let shell = e.add("CLOSED_SHELL('',(\{refs(faces)}))")
  let solid = e.add("MANIFOLD_SOLID_BREP('',#\{shell})")
  let origin = e.frame(Frame::new(vec3_zero, vec3_z, vec3_x))
  let rep = e.add(
    "ADVANCED_BREP_SHAPE_REPRESENTATION('',(#\{solid},#\{origin}),#\{context})",
  )
  e.add("SHAPE_DEFINITION_REPRESENTATION(#\{shape},#\{rep})") |> ignore
  e.text.write_string("ENDSEC;\nEND-ISO-10303-21;\n")
  e.text.to_string()
}
