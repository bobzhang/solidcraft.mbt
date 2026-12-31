// Ported from solidcore/crates/solidcore-step/src/write/product.rs and
// crates/kernel-solidcore/src/step_out.rs: whole AP242 files of products, assemblies, names and
// colours. Not here: layers, physical materials, part numbers and revisions, and PMI.

///|
/// A surface colour.
#derive(Eq, @debug.Debug)
pub(all) struct Color {
  /// Red, green and blue (sRGB), each from 0 to 1.
  rgb : (Float, Float, Float)
  /// From 0 (invisible) to 1 (opaque).
  opacity : Float
  /// Empty for none.
  name : String
}

///|
/// An opaque colour without a name.
pub fn Color::rgb(r : Float, g : Float, b : Float) -> Color {
  { rgb: (r, g, b), opacity: 1.0, name: "", }
}

///|
/// A named body to write, in millimetres.
#derive(Eq, @debug.Debug)
pub(all) struct Part {
  name : String
  body : @brep.Brep
  color : Color?
  /// Faces with colours of their own: an index into the body's faces, and its colour.
  faces : Array[(Int32, Color)]
}

///|
pub fn Part::new(
  name : String,
  body : @brep.Brep,
  color? : Color,
  faces~ : Array[(Int32, Color)] = [],
) -> Part {
  { name, body, color, faces, }
}

///|
/// A part or assembly of a file: its own bodies, and placed children.
#derive(Eq, @debug.Debug)
pub(all) struct Product {
  name : String
  parts : Array[Part]
  children : Array[Child]
}

///|
/// An occurrence of a product in another.
#derive(Eq, @debug.Debug)
pub(all) struct Child {
  /// Its index in the list of products.
  product : Int32
  /// A rotation and a translation.
  place : @geom.Matrix
  /// The occurrence's name; empty for the product's and a number.
  name : String
}

///|
/// What a file's header says about it. Every field may be empty.
#derive(Eq, @debug.Debug)
pub(all) struct Header {
  /// The file's own name. The bodies `write` takes are one part, named after it.
  file_name : String
  /// ISO 8601.
  time : String
  author : String
  organization : String
  /// Empty for "SolidCraft model", what the original writes.
  description : String
}

///|
pub fn Header::new(
  file_name~ : String = "",
  time~ : String = "",
  author~ : String = "",
  organization~ : String = "",
  description~ : String = "",
) -> Header {
  { file_name, time, author, organization, description, }
}

///|
/// What the original writes as the program that wrote the file. Its reader knows by it a
/// surface model of closed shells as a closed surface, not as the solid it encloses; this
/// package's files are the same in that, so they say the same.
const PREPROCESSOR : String = "SolidCraft"

///|
/// The least distance uncertainty written, mm.
const MIN_UNCERTAINTY : Double = 1.0e-6

///|
/// The deepest assembly written.
const MAX_LEVELS : Int32 = 65

///|
/// The text of a STEP file (AP242) with the bodies as one part, in millimetres.
pub fn write(
  parts : Array[Part],
  header~ : Header = Header::new(),
  brief~ : Bool = false,
) -> String raise StepError {
  let mut name = header.file_name
  for suffix in [".step", ".stp"] {
    while name.to_lower().has_suffix(suffix) {
      name = name[:name.length() - suffix.length()].to_owned()
    }
  }
  write_products([{ name, parts, children: [], }], 0, header~, brief~)
}

///|
/// The text of a STEP file (AP242) of an assembly: `products[root]` and all it holds.
/// With `brief`, edges between planes are without their curves in the planes' own coordinates, which
/// any reader finds from the edge: a text half as long where all is flat.
pub fn write_products(
  products : Array[Product],
  root : Int32,
  header~ : Header = Header::new(),
  brief~ : Bool = false,
) -> String raise StepError {
  let n = products.length()
  guard root >= 0 && root < n else { raise Refused("nothing to export") }
  let reach = Array::make(n, false)
  let todo = [root]
  while todo.pop() is Some(p) {
    if !reach[p] {
      reach[p] = true
      for c in products[p].children {
        guard c.product >= 0 && c.product < n else {
          raise Refused("bad component reference")
        }
        todo.push(c.product)
      }
    }
  }
  let reached = []
  for i, p in products {
    if reach[i] {
      reached.push((i, p))
    }
  }
  if !reached
    .iter()
    .any(p => p.1.parts.iter().any(b => !b.body.faces.is_empty())) {
    raise Refused("nothing to export")
  }
  guard tree_height(products, Array::make(n, 0), root, 0) > 0 else {
    raise Refused("the component tree is recursive")
  }
  let mut uncertainty = MIN_UNCERTAINTY
  for p in reached {
    for b in p.1.parts {
      check_part(b)
      uncertainty = fmax(uncertainty, accuracy(b.body))
    }
  }
  let w = Writer::after(head(header), brief~)
  let app = w.add_distinct("APPLICATION_CONTEXT", [
    Text("managed model based 3d engineering"),
  ])
  w.add_distinct("APPLICATION_PROTOCOL_DEFINITION", [
    Text("international standard"),
    Text("ap242_managed_model_based_3d_engineering"),
    Int(2014),
    Ref(app),
  ])
  |> ignore
  let product_context = w.add_distinct("PRODUCT_CONTEXT", [
    unnamed,
    Ref(app),
    Text("mechanical"),
  ])
  let definition_context = w.add_distinct("PRODUCT_DEFINITION_CONTEXT", [
    Text("part definition"),
    Ref(app),
    Text("design"),
  ])
  let mm = w.add_complex([
    ("LENGTH_UNIT", []),
    ("NAMED_UNIT", [Derived]),
    ("SI_UNIT", [Enum("MILLI"), Enum("METRE")]),
  ])
  let rad = w.add_complex([
    ("NAMED_UNIT", [Derived]),
    ("PLANE_ANGLE_UNIT", []),
    ("SI_UNIT", [Null, Enum("RADIAN")]),
  ])
  let sr = w.add_complex([
    ("NAMED_UNIT", [Derived]),
    ("SI_UNIT", [Null, Enum("STERADIAN")]),
    ("SOLID_ANGLE_UNIT", []),
  ])
  let units = [mm, rad, sr]
  // The loosest body's accuracy; a finer body has a context of its own.
  let context = w.context(units, uncertainty, 1)
  let finer : Array[(Double, Int32)] = []
  let origin = w.placement({
    origin: @values.vec3_zero,
    axis: @values.vec3_z,
    x: @values.vec3_x,
  })
  // Where the children go, made before their parent's representation.
  let places : Array[Array[Int32]] = Array::makei(n, _ => [])
  for p in reached {
    for c in p.1.children {
      let (o, z, x) = rigid_frame(c.place)
      let o = w.point(o)
      let z = w.direction(z)
      let x = w.direction(x)
      places[p.0].push(
        w.add_distinct("AXIS2_PLACEMENT_3D", [unnamed, Ref(o), Ref(z), Ref(x)]),
      )
    }
  }
  let definitions = Array::make(n, 0)
  let shapes = Array::make(n, 0)
  let ids = []
  let styled = []
  for entry in reached {
    let (i, p) = entry
    let name = Out::Text(p.shown_name())
    let id = w.add_distinct("PRODUCT", [
      unnamed,
      name,
      unnamed,
      refs([product_context]),
    ])
    ids.push(id)
    let formation = w.add_distinct("PRODUCT_DEFINITION_FORMATION", [
      unnamed,
      unnamed,
      Ref(id),
    ])
    let definition = w.add_distinct("PRODUCT_DEFINITION", [
      Text("design"),
      unnamed,
      Ref(formation),
      Ref(definition_context),
    ])
    let shape = w.add_distinct("PRODUCT_DEFINITION_SHAPE", [
      unnamed,
      unnamed,
      Ref(definition),
    ])
    let rep = w.add_distinct("SHAPE_REPRESENTATION", [
      name,
      refs([origin, ..places[i]]),
      Ref(context),
    ])
    w.add_distinct("SHAPE_DEFINITION_REPRESENTATION", [Ref(shape), Ref(rep)])
    |> ignore
    definitions[i] = definition
    shapes[i] = rep
    // The part's solids and its sheets, each in runs of bodies that share a context. The
    // original's reader meets the last run first, so they are written last first.
    let solids : Array[(Int32, Array[Int32])] = []
    let sheets : Array[(Int32, Array[Int32])] = []
    for b in p.parts {
      let before = w.non_finite
      let written = w.body(b.body, b.name) catch {
        Refused(m) => raise Refused("STEP export of '\{b.name}': \{m}")
        NotCovered(m) => raise NotCovered("STEP export of '\{b.name}': \{m}")
      }
      if w.non_finite != before {
        raise not_finite(b)
      }
      let open = [..written.sheets, ..written.closed_sheets]
      if b.color is Some(c) {
        for item in [..written.solids, ..open] {
          styled.push(w.style(item, c))
        }
      }
      for face in b.faces {
        for id in written.faces[face.0] {
          styled.push(w.style(id, face.1))
        }
      }
      let own = accuracy(b.body)
      let context = if own < uncertainty {
        match finer.iter().find_first(f => f.0 == own) {
          Some(f) => f.1
          None => {
            let c = w.context(units, own, finer.length() + 2)
            finer.push((own, c))
            c
          }
        }
      } else {
        context
      }
      let add = (runs : Array[(Int32, Array[Int32])], items : Array[Int32]) => {
        if items.is_empty() {
          return
        }
        if runs.last() is Some((c, list)) && c == context {
          list.append(items)
        } else {
          runs.push((context, items.copy()))
        }
      }
      add(solids, written.solids)
      add(sheets, open)
    }
    for
      kind in [
        ("ADVANCED_BREP_SHAPE_REPRESENTATION", solids),
        ("MANIFOLD_SURFACE_SHAPE_REPRESENTATION", sheets),
      ] {
      for k in 0..<kind.1.length() {
        let (context, items) = kind.1[kind.1.length() - 1 - k]
        let own = w.add_distinct(kind.0, [
          name,
          refs([..items, origin]),
          Ref(context),
        ])
        w.add_distinct("SHAPE_REPRESENTATION_RELATIONSHIP", [
          unnamed,
          unnamed,
          Ref(rep),
          Ref(own),
        ])
        |> ignore
      }
    }
  }
  w.add_distinct("PRODUCT_RELATED_PRODUCT_CATEGORY", [
    Text("part"),
    unnamed,
    refs(ids),
  ])
  |> ignore
  for entry in reached {
    let (i, p) = entry
    for k, c in p.children {
      let name = Out::Text(
        if c.name.trim().is_empty() {
          "\{products[c.product].shown_name()}:\{k + 1}"
        } else {
          c.name
        },
      )
      let usage = w.add_distinct("NEXT_ASSEMBLY_USAGE_OCCURRENCE", [
        name,
        name,
        unnamed,
        Ref(definitions[i]),
        Ref(definitions[c.product]),
        Null,
      ])
      let shape = w.add_distinct("PRODUCT_DEFINITION_SHAPE", [
        unnamed,
        unnamed,
        Ref(usage),
      ])
      let moved = w.add_distinct("ITEM_DEFINED_TRANSFORMATION", [
        unnamed,
        unnamed,
        Ref(origin),
        Ref(places[i][k]),
      ])
      let relation = w.add_complex([
        (
          "REPRESENTATION_RELATIONSHIP",
          [unnamed, unnamed, Ref(shapes[c.product]), Ref(shapes[i])],
        ),
        ("REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION", [Ref(moved)]),
        ("SHAPE_REPRESENTATION_RELATIONSHIP", []),
      ])
      w.add_distinct("CONTEXT_DEPENDENT_SHAPE_REPRESENTATION", [
        Ref(relation),
        Ref(shape),
      ])
      |> ignore
    }
  }
  if !styled.is_empty() {
    w.add_distinct("MECHANICAL_DESIGN_GEOMETRIC_PRESENTATION_REPRESENTATION", [
      unnamed,
      refs(styled),
      Ref(context),
    ])
    |> ignore
  }
  w.text.write_string("ENDSEC;\nEND-ISO-10303-21;\n")
  w.text.to_string()
}

///|
fn Product::shown_name(self : Product) -> String {
  if self.name.trim().is_empty() {
    "Part"
  } else {
    self.name
  }
}

///|
/// The file up to its first entity.
fn head(h : Header) -> String {
  let t = text_literal
  let description = if h.description.is_empty() {
    "SolidCraft model"
  } else {
    h.description
  }
  "ISO-10303-21;\nHEADER;\nFILE_DESCRIPTION((\{t(description)}),'2;1');\n" +
  "FILE_NAME(\{t(h.file_name)},\{t(h.time)},(\{t(h.author)}),(\{t(h.organization)}),\{t(PREPROCESSOR)},'SolidCraft','');\n" +
  "FILE_SCHEMA(('AP242_MANAGED_MODEL_BASED_3D_ENGINEERING_MIM_LF { 1 0 10303 442 1 1 4 }'));\nENDSEC;\nDATA;\n"
}

///|
fn not_finite(b : Part) -> StepError {
  Refused(
    "STEP export of '\{b.name}': its geometry holds a number that is not finite",
  )
}

///|
fn check_part(b : Part) -> Unit raise StepError {
  let fraction = (x : Float) => x >= 0.0 && x <= 1.0
  let fine = (c : Color) => {
    fraction(c.rgb.0) &&
    fraction(c.rgb.1) &&
    fraction(c.rgb.2) &&
    fraction(c.opacity)
  }
  if !(b.color is None || (b.color is Some(c) && fine(c))) ||
    !b.faces.iter().all(f => fine(f.1)) {
    raise Refused(
      "STEP export of '\{b.name}': a colour or opacity is not a number from 0 to 1",
    )
  }
  if !b.body.vertices.iter().all(v => v.point.is_finite()) {
    raise not_finite(b)
  }
  let n = b.body.faces.length()
  for f in b.faces {
    if f.0 < 0 || f.0 >= n {
      raise Refused(
        "STEP export of '\{b.name}': face \{f.0} has a colour, but the body has \{n} faces",
      )
    }
  }
}

///|
/// A body's accuracy: the loosest tolerance of its record, edges and vertices. STEP keeps no
/// tolerance for an edge.
fn accuracy(b : @brep.Brep) -> Double {
  let mut most = MIN_UNCERTAINTY
  let see = (t : Double) => if t.is_finite() { most = fmax(most, t) }
  see(b.tolerance)
  b.edges.each(e => see(e.tolerance))
  b.vertices.each(v => see(v.tolerance))
  most
}

///|
/// The levels of the tree under `p`, 0 where it holds itself or is deeper than `MAX_LEVELS`.
/// `marks`: 0 for a product not met, -1 for one on the way here, else its levels.
fn tree_height(
  products : Array[Product],
  marks : Array[Int32],
  p : Int32,
  level : Int32,
) -> Int32 {
  if level >= MAX_LEVELS || marks[p] < 0 {
    return 0
  }
  if marks[p] > 0 {
    return if level + marks[p] <= MAX_LEVELS { marks[p] } else { 0 }
  }
  marks[p] = -1
  let mut below = 0
  for c in products[p].children {
    let h = tree_height(products, marks, c.product, level + 1)
    if h == 0 {
      return 0
    }
    if h > below {
      below = h
    }
  }
  marks[p] = below + 1
  below + 1
}

///|
/// The placement's origin and its z and x axes, refused unless it is a rotation and a
/// translation.
fn rigid_frame(m : @geom.Matrix) -> (Vec3, Vec3, Vec3) raise StepError {
  let axis = (r : @geom.Row4) => @values.vec3(r.x, r.y, r.z)
  let (x, y, z, t) = (axis(m.x), axis(m.y), axis(m.z), axis(m.t))
  let small = (d : Double) => d.abs() < 1.0e-6
  guard small(x.dot(x) - 1.0) &&
    small(y.dot(y) - 1.0) &&
    small(z.dot(z) - 1.0) &&
    small(x.dot(y)) &&
    small(x.dot(z)) &&
    small(y.dot(z)) &&
    x.cross(y).dot(z) > 0.999999 &&
    small(m.x.w) &&
    small(m.y.w) &&
    small(m.z.w) &&
    small(m.t.w - 1.0) &&
    t.is_finite() else {
    raise Refused(
      "component placements must be rigid (rotation and translation) to export as STEP",
    )
  }
  (t, z, x)
}

///|
/// A representation context in millimetres, radians and steradians that states its accuracy.
fn Writer::context(
  self : Writer,
  units : Array[Int32],
  uncertainty : Double,
  number : Int32,
) -> Int32 {
  let stated = self.add_distinct("UNCERTAINTY_MEASURE_WITH_UNIT", [
    Typed("LENGTH_MEASURE", [Real(uncertainty)]),
    Ref(units[0]),
    Text("distance_accuracy_value"),
    Text("confusion accuracy"),
  ])
  self.add_complex([
    ("GEOMETRIC_REPRESENTATION_CONTEXT", [Int(3)]),
    ("GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT", [refs([stated])]),
    ("GLOBAL_UNIT_ASSIGNED_CONTEXT", [refs(units)]),
    (
      "REPRESENTATION_CONTEXT",
      [Text("Context #\{number}"), Text("3D Context with UNIT and UNCERTAINTY")],
    ),
  ])
}

///|
/// A surface colour for an item.
fn Writer::style(self : Writer, item : Int32, c : Color) -> Int32 {
  let rgb = self.add("COLOUR_RGB", [
    Text(c.name),
    Real(c.rgb.0.to_double()),
    Real(c.rgb.1.to_double()),
    Real(c.rgb.2.to_double()),
  ])
  let fill = self.add("FILL_AREA_STYLE_COLOUR", [unnamed, Ref(rgb)])
  let fill = self.add("FILL_AREA_STYLE", [unnamed, refs([fill])])
  let sides = [self.add("SURFACE_STYLE_FILL_AREA", [Ref(fill)])]
  if c.opacity < 1.0 {
    let clear = self.add("SURFACE_STYLE_TRANSPARENT", [
      Real(1.0 - c.opacity.to_double()),
    ])
    sides.push(
      self.add("SURFACE_STYLE_RENDERING_WITH_PROPERTIES", [
        Enum("NORMAL_SHADING"),
        Ref(rgb),
        refs([clear]),
      ]),
    )
  }
  let side = self.add("SURFACE_SIDE_STYLE", [unnamed, refs(sides)])
  let usage = self.add("SURFACE_STYLE_USAGE", [Enum("BOTH"), Ref(side)])
  let style = self.add("PRESENTATION_STYLE_ASSIGNMENT", [refs([usage])])
  self.add_distinct("STYLED_ITEM", [Text("color"), refs([style]), Ref(item)])
}
