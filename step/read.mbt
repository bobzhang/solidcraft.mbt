// Ported from crates/kernel-solidcore/src/step_in/mod.rs and
// solidcore/crates/solidcore-step/src/topology.rs: which bodies a file has, where its assembly
// puts them, their names and colours. Not here: triangles (AP242 tessellated shapes), layers,
// materials, hidden items, PMI and the figures a file states to check a read against; a note
// names what is left out.

///|
/// What a STEP file holds.
#derive(Eq, @debug.Debug)
pub(all) struct Import {
  /// Every body, in millimetres, where the file's assembly puts it: one that is used several
  /// times is there several times.
  parts : Array[Part]
  /// What a reader of the file should know, in plain words: bodies that could not be read and
  /// why, and what was mended.
  notes : Array[String]
  /// The bodies of the file that could not be read.
  left_out : Array[LeftOut]
  /// The places in `parts` of those that lack faces that could not be read.
  lacking : Array[Int32]
}

///|
/// A body a file has that could not be read.
#derive(Eq, @debug.Debug)
pub(all) struct LeftOut {
  /// Its place among all the bodies of the file, those that were read and those that were not.
  at : Int32
  name : String
  why : StepError
}

///|
/// The most bodies and products read, and the deepest assembly.
const MAX_BODIES : Int32 = 10_000

///|
const MAX_VISITS : Int32 = 100_000

///|
const MAX_ASSEMBLY : Int32 = 64

///|
/// The most faces of all bodies placed.
const MAX_PLACED_FACES : Int32 = 1_000_000

///|
/// The most notes kept.
const MAX_NOTES : Int32 = 200

///|
/// A body as the file defines it.
priv struct Defined {
  name : String
  /// The body, or why it can't be read.
  body : Result[@brep.Brep, StepError]
  color : Color?
  faces : Array[(Int32, Color)]
  /// Some of its faces could not be read.
  lacking : Bool
}

///|
priv struct Importer {
  ex : Exchange
  /// Whether closed surface models are closed surfaces.
  own : Bool
  /// Each representation's items and context.
  reps : @hashmap.HashMap[Int64, (Array[Int64], Int64?)]
  rep_links : @hashmap.HashMap[Int64, Array[Int64]]
  /// The representations of each product definition's shape.
  shapes : @hashmap.HashMap[Int64, Array[Int64]]
  /// The usages of others in each product definition.
  children : @hashmap.HashMap[Int64, Array[Int64]]
  /// The relationship that places each usage.
  places : @hashmap.HashMap[Int64, Int64]
  colors : @hashmap.HashMap[Int64, Color]
  geos : @hashmap.HashMap[Int64, Geo]
  bodies : @hashmap.HashMap[(Int64, Int64), Array[Defined]]
  used : @hashmap.HashMap[Int64, Bool]
  parts : Array[Part]
  left_out : Array[LeftOut]
  lacking : Array[Int32]
  /// The items made of triangles, and the products they are of.
  meshes : Array[(Int64, String)]
  notes : Array[String]
  noted : @hashmap.HashMap[String, Bool]
  work : Work
  mut visits : Int32
  mut faces : Int32
}

///|
/// The bodies of a STEP file (AP203, AP214 or AP242): its solids and surface models. A file
/// that is not STEP is refused; a body of it that can't be read is left out, with a note.
///
/// `closed_surfaces` says how a surface model whose shells are all closed is read in a file
/// SolidCraft wrote: as the closed surface it was, or (a design saved before the app could tell,
/// without `closed_surface_models`) as the solid it encloses, as in any other program's file.
pub fn read(
  data : BytesView,
  closed_surfaces~ : Bool = true,
) -> Import raise StepError {
  let ex = parse(data)
  let i = {
    ex,
    own: closed_surfaces && ex.preprocessor.trim() == PREPROCESSOR,
    reps: @hashmap.HashMap([]),
    rep_links: @hashmap.HashMap([]),
    shapes: @hashmap.HashMap([]),
    children: @hashmap.HashMap([]),
    places: @hashmap.HashMap([]),
    colors: @hashmap.HashMap([]),
    geos: @hashmap.HashMap([]),
    bodies: @hashmap.HashMap([]),
    used: @hashmap.HashMap([]),
    parts: [],
    left_out: [],
    lacking: [],
    meshes: [],
    notes: [],
    noted: @hashmap.HashMap([]),
    work: Work::new(),
    visits: 0,
    faces: 0,
  }
  i.index()
  i.walk()
  // Triangles beside a solid are only how it is shown.
  if i.parts.is_empty() && i.left_out.is_empty() {
    for m in i.meshes {
      let why = NotCovered("not supported yet: a body of triangles")
      let at = i.left_out.length()
      if at >= MAX_BODIES {
        break
      }
      i.note(
        "product '\{m.1}', tessellated item #\{m.0}: not imported: \{why.message()}",
      )
      i.left_out.push({ at, name: m.1, why, })
    }
  } else if !i.meshes.is_empty() {
    i.note("the file's triangles (\{i.meshes.length()} items) are not read")
  }
  if ex.repeated > 0 {
    i.note(
      "\{ex.repeated} entity ids are defined twice (first #\{ex.first_repeated}); the first definitions were used",
    )
  }
  if schema_warning(ex.schemas) is Some(warning) {
    i.note(warning)
  }
  if i.parts.is_empty() && i.notes.is_empty() {
    i.note("the file has no solids")
  }
  { parts: i.parts, notes: i.notes, left_out: i.left_out, lacking: i.lacking, }
}

///|
fn Importer::note(self : Importer, text : String) -> Unit {
  if self.noted.get(text) is Some(_) {
    return
  }
  self.noted.set(text, true)
  if self.notes.length() < MAX_NOTES {
    self.notes.push(text)
  } else if self.notes.length() == MAX_NOTES {
    self.notes.push("and more")
  }
}

///|
fn[K : Hash + Eq, V] add_to(
  map : @hashmap.HashMap[K, Array[V]],
  key : K,
  value : V,
) -> Unit {
  match map.get(key) {
    Some(list) => list.push(value)
    None => map.set(key, [value])
  }
}

///|
/// The items a value refers to, itself or in lists four deep.
fn refs_in(v : Val, out : Array[Int64], depth : Int32) -> Unit {
  match v {
    Ref(r) => out.push(r)
    List(items) | Typed(items) =>
      if depth < 4 {
        for x in items {
          refs_in(x, out, depth + 1)
        }
      }
    _ => ()
  }
}

///|
fn is_solid_item(name : String) -> Bool {
  match name {
    "MANIFOLD_SOLID_BREP"
    | "BREP_WITH_VOIDS"
    | "SHELL_BASED_SURFACE_MODEL"
    | "FACETED_BREP" => true
    _ => false
  }
}

///|
fn is_shell(name : String) -> Bool {
  match name {
    "CLOSED_SHELL"
    | "ORIENTED_CLOSED_SHELL"
    | "OPEN_SHELL"
    | "ORIENTED_OPEN_SHELL" => true
    _ => false
  }
}

///|
fn is_face(name : String) -> Bool {
  match name {
    "ADVANCED_FACE" | "FACE_SURFACE" | "FACE" | "ORIENTED_FACE" => true
    _ => false
  }
}

///|
/// A representation's name, items and context.
fn representation(e : Entity) -> Array[Val]? {
  let p = match e.record("REPRESENTATION") {
    Some(p) => p
    None =>
      if !e.is_complex() && e.name().has_suffix("REPRESENTATION") {
        e.params()
      } else {
        return None
      }
  }
  if p.length() >= 3 && p[1] is List(_) {
    Some(p)
  } else {
    None
  }
}

///|
/// Finds the file's representations, products, usages and colours.
fn Importer::index(self : Importer) -> Unit {
  let ex = self.ex
  let shape_of : @hashmap.HashMap[Int64, Int64] = @hashmap.HashMap([])
  let defined = []
  let dependent = []
  for id in ex.order {
    guard ex.get(id) is Some(e) else { continue }
    if representation(e) is Some(p) {
      let items = []
      if p[1] is List(list) {
        for v in list {
          if v is Ref(r) {
            items.push(r)
          }
        }
      }
      let context = if p[2] is Ref(c) { Some(c) } else { None }
      self.reps.set(id, (items, context))
    }
    if e.is_complex() {
      continue
    }
    match e.name() {
      "PRODUCT_DEFINITION_SHAPE" | "SHAPE_ASPECT" | "PROPERTY_DEFINITION" =>
        if e.ref_at(2) is Some(d) {
          shape_of.set(id, d)
        }
      "SHAPE_DEFINITION_REPRESENTATION" =>
        if e.ref_at(0) is Some(d) && e.ref_at(1) is Some(r) {
          defined.push((d, r))
        }
      "CONTEXT_DEPENDENT_SHAPE_REPRESENTATION" =>
        if e.ref_at(0) is Some(r) && e.ref_at(1) is Some(d) {
          dependent.push((r, d))
        }
      "NEXT_ASSEMBLY_USAGE_OCCURRENCE"
      | "ASSEMBLY_COMPONENT_USAGE"
      | "SPECIFIED_HIGHER_USAGE_OCCURRENCE" =>
        if e.ref_at(3) is Some(a) && e.ref_at(4) is Some(_) {
          add_to(self.children, a, id)
        }
      "SHAPE_REPRESENTATION_RELATIONSHIP" | "REPRESENTATION_RELATIONSHIP" =>
        if e.ref_at(2) is Some(a) && e.ref_at(3) is Some(b) {
          add_to(self.rep_links, a, b)
          add_to(self.rep_links, b, a)
        }
      "STYLED_ITEM" | "OVER_RIDING_STYLED_ITEM" =>
        if e.ref_at(2) is Some(item) &&
          self.colors.get(item) is None &&
          self.color(e.at(1)) is Some(c) {
          self.colors.set(item, c)
        }
      _ => ()
    }
  }
  for d in defined {
    if shape_of.get(d.0) is Some(pd) {
      add_to(self.shapes, pd, d.1)
    }
  }
  for d in dependent {
    if shape_of.get(d.1) is Some(usage) {
      self.places.set(usage, d.0)
    }
  }
}

///|
/// The surface colour a list of styles gives, and how see-through it is.
fn Importer::color(self : Importer, styles : Val) -> Color? {
  let queue = []
  refs_in(styles, queue, 0)
  let seen : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  let mut found : ((Float, Float, Float), String)? = None
  let mut opacity = Float::from_double(1.0)
  while queue.pop() is Some(id) {
    if seen.length() > 64 {
      break
    }
    if seen.get(id) is Some(_) {
      continue
    }
    seen.set(id, true)
    guard self.ex.get(id) is Some(e) else { continue }
    match e.name() {
      "CURVE_STYLE"
      | "CURVE_STYLE_RENDERING"
      | "POINT_STYLE"
      | "SYMBOL_STYLE"
      | "TEXT_STYLE"
      | "NULL_STYLE"
      | "SURFACE_STYLE_BOUNDARY"
      | "SURFACE_STYLE_SILHOUETTE"
      | "SURFACE_STYLE_SEGMENTATION_CURVE"
      | "SURFACE_STYLE_CONTROL_GRID"
      | "SURFACE_STYLE_PARAMETER_LINE" => continue
      "SURFACE_STYLE_TRANSPARENT" => {
        if e.at(0).number() is Some(t) {
          opacity = Float::from_double(1.0 - fmax(0.0, fmin(1.0, t)))
        }
        continue
      }
      "COLOUR_RGB" => {
        let part = (i : Int32) => {
          match e.at(i).number() {
            Some(x) => Float::from_double(fmax(0.0, fmin(1.0, x)))
            None => Float::from_double(0.0)
          }
        }
        if found is None {
          found = Some(((part(1), part(2), part(3)), text_of(e.at(0))))
        }
        continue
      }
      "DRAUGHTING_PRE_DEFINED_COLOUR" => {
        let name = text_of(e.at(0))
        let (r, g, b) = match name {
          "red" => (1.0, 0.0, 0.0)
          "green" => (0.0, 1.0, 0.0)
          "blue" => (0.0, 0.0, 1.0)
          "yellow" => (1.0, 1.0, 0.0)
          "magenta" => (1.0, 0.0, 1.0)
          "cyan" => (0.0, 1.0, 1.0)
          "black" => (0.0, 0.0, 0.0)
          _ => (1.0, 1.0, 1.0)
        }
        if found is None {
          let f = Float::from_double
          found = Some(((f(r), f(g), f(b)), name))
        }
        continue
      }
      _ => ()
    }
    for r in e.records {
      for v in r.1 {
        refs_in(v, queue, 0)
      }
    }
  }
  match found {
    Some((rgb, name)) => Some({ rgb, opacity, name, })
    None => None
  }
}

///|
fn text_of(v : Val) -> String {
  match v {
    Text(s) => s.trim().to_owned()
    _ => ""
  }
}

///|
/// A name that says nothing: empty, a bare number, or what a translator puts in.
fn says_nothing(name : String) -> Bool {
  let n = name.trim().to_owned().to_lower()
  let plain = (s : StringView) => {
    s
    .iter()
    .all(c => {
      (c >= '0' && c <= '9') ||
      c == '.' ||
      c == '-' ||
      c == '_' ||
      c == ' ' ||
      c == '(' ||
      c == ')'
    })
  }
  n.has_prefix("(") ||
  n == "import" ||
  n == "unnamed" ||
  n == "none" ||
  n.contains("step translator") ||
  n.contains("step processor") ||
  plain(n) ||
  ["body", "solid", "shell"]
  .iter()
  .any(p => n.has_prefix(p) && plain(n[p.length():]))
}

///|
/// The name (else the id) of a definition's product; a bare number gives way to the name of its
/// shape.
fn Importer::product_name(self : Importer, pd : Int64) -> String {
  guard self.ex.get(pd) is Some(e) &&
    e.ref_at(2) is Some(f) &&
    self.ex.get(f) is Some(f) &&
    f.ref_at(2) is Some(p) &&
    self.ex.get(p) is Some(p) else {
    return "Import"
  }
  let name = text_of(p.at(1))
  let name = if name.is_empty() { text_of(p.at(0)) } else { name }
  if says_nothing(name) {
    for r in self.shapes.get(pd).unwrap_or([]) {
      if self.ex.get(r) is Some(e) && representation(e) is Some(p) {
        let shape = text_of(p[0])
        if !says_nothing(shape) {
          return shape
        }
      }
    }
  }
  if name.is_empty() {
    "Import"
  } else {
    name
  }
}

///|
/// A representation and those that are the same shape's.
fn Importer::linked(
  self : Importer,
  reps : Array[Int64],
) -> Array[Int64] raise StepError {
  let out = []
  let seen : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  let queue = reps.copy()
  let mut at = 0
  while at < queue.length() {
    let r = queue[at]
    at += 1
    if seen.get(r) is Some(_) {
      continue
    }
    seen.set(r, true)
    out.push(r)
    let more = self.rep_links.get(r).unwrap_or([])
    self.work.spend(8 + 8 * more.length())
    queue.append(more)
  }
  out
}

///|
/// The reader of the geometry in a context.
fn Importer::geo(self : Importer, context : Int64?) -> Geo {
  let key = context.unwrap_or(-1L)
  if self.geos.get(key) is Some(g) {
    return g
  }
  let (units, note) = self.ex.units(context)
  if note is Some(n) {
    self.note(n)
  }
  let g = Geo::new(self.ex, units, self.work)
  self.geos.set(key, g)
  g
}

///|
fn matrix_of(p : Placement) -> @geom.Matrix {
  @geom.Matrix::of_axes(p.x, p.y(), p.axis, p.origin)
}

///|
/// A placement backwards; an operator's may scale, stretch and mirror. `None` for one that
/// flattens.
fn matrix_back(m : @geom.Matrix) -> @geom.Matrix? {
  let (x, y, z, t) = (m.x.xyz(), m.y.xyz(), m.z.xyz(), m.t.xyz())
  let size = x.dot(y.cross(z))
  let rows = [y.cross(z), z.cross(x), x.cross(y)].map(r => r.scale(1.0 / size))
  guard rows is [a, b, c] && rows.all(r => r.is_finite()) else { return None }
  Some(
    @geom.Matrix::of_axes(
      @values.vec3(a.x, b.x, c.x),
      @values.vec3(a.y, b.y, c.y),
      @values.vec3(a.z, b.z, c.z),
      @values.vec3(-t.dot(a), -t.dot(b), -t.dot(c)),
    ),
  )
}

///|
/// The attributes of a transformation operator from `axis1` on: its name and its description
/// come first, and some writers leave out the second, some write three.
fn operator_attributes(e : Entity) -> Array[Val] {
  let p = e.params()
  let described = if e.name().has_suffix("NON_UNIFORM") { 9 } else { 7 }
  let labels = match p.get(1) {
    Some(Ref(_)) => 1
    Some(Null) if p.length() + 1 == described => 1
    _ if p.length() == described + 1 && !(p.get(2) is Some(Ref(_))) => 3
    _ => 2
  }
  if labels < p.length() {
    p[labels:].to_owned()
  } else {
    []
  }
}

///|
/// The unit axes of a transformation operator from its `axis1`, `axis2` and `axis3`, as ISO
/// 10303-42 `base_axis` derives them: z from `axis3` (+z without one), x from `axis1` square to
/// z, y from `axis2` (+y without one) square to both, so it is a mirror where that y is against
/// z × x. Where nothing is left of `axis2` y is z × x.
fn operator_axes(
  axis1 : Vec3?,
  axis2 : Vec3?,
  axis3 : Vec3?,
) -> (Vec3, Vec3, Vec3)? {
  let unit = (v : Vec3) => if v.len() > 1.0e-12 { unit_or(v) } else { None }
  let z = axis3.unwrap_or(@values.vec3_z)
  let a = axis1.unwrap_or(
    if z == @values.vec3_x || z == -@values.vec3_x {
      @values.vec3_y
    } else {
      @values.vec3_x
    },
  )
  guard unit(a - z.scale(a.dot(z))) is Some(x) else { return None }
  let b = axis2.unwrap_or(@values.vec3_y)
  let y = unit(b - z.scale(b.dot(z)) - x.scale(b.dot(x))).unwrap_or(z.cross(x))
  Some((x, y, z))
}

///|
/// The place an item says: a placement's frame, or a transformation operator with its scale or
/// its three.
fn Importer::frame(
  self : Importer,
  item : Int64,
  geo : Geo,
) -> @geom.Matrix raise StepError {
  let e = self.ex.entity(item)
  if !(e.name()
    is ("CARTESIAN_TRANSFORMATION_OPERATOR_3D"
    | "CARTESIAN_TRANSFORMATION_OPERATOR_3D_NON_UNIFORM")) {
    return matrix_of(geo.placement(item))
  }
  // axis1, axis2, origin, scale, axis3, scale2, scale3
  let p = operator_attributes(e)
  let direction = (i : Int32) => {
    match p.get(i) {
      None | Some(Null) => None
      Some(v) => Some(geo.direction(reference(v, "transformation direction")))
    }
  }
  let scale = (i : Int32, plain : Double) => {
    match p.get(i) {
      None | Some(Null) => plain
      Some(v) => {
        let s = number(v, "transformation scale")
        if s == 0.0 || !s.is_finite() {
          raise Refused("#\{item}: a transformation of no scale")
        }
        s
      }
    }
  }
  let o = geo.point(reference(param_of(p, 2), "transformation origin"))
  let k = scale(3, 1.0)
  let (ky, kz) = (scale(5, k), scale(6, k))
  guard operator_axes(direction(0), direction(1), direction(4))
    is Some((x, y, z)) else {
    raise Refused("#\{item}: a transformation without its axes")
  }
  @geom.Matrix::of_axes(x.scale(k), y.scale(ky), z.scale(kz), o)
}

///|
/// Where a usage puts what it uses, in the assembly.
fn Importer::placement_of(
  self : Importer,
  usage : Int64,
  child : Array[Int64],
) -> @geom.Matrix {
  guard self.places.get(usage) is Some(relation) else {
    return @geom.matrix_identity
  }
  let read = () => {
    let e = self.ex.entity(relation)
    guard e.record("REPRESENTATION_RELATIONSHIP") is Some(rr) else {
      raise Refused("no representations")
    }
    let r1 = reference(param_of(rr, 2), "representation")
    let r2 = reference(param_of(rr, 3), "representation")
    let op = match e.record("REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION") {
      Some([v, ..]) => reference(v, "transformation")
      _ => raise Refused("no transformation")
    }
    let geo_of = (r : Int64) => {
      self.geo(
        match self.reps.get(r) {
          Some(r) => r.1
          None => None
        },
      )
    }
    let (g1, g2) = (geo_of(r1), geo_of(r2))
    let t = self.ex.entity(op)
    if t.name() != "ITEM_DEFINED_TRANSFORMATION" {
      return self.frame(op, g2)
    }
    let i1 = reference(t.at(2), "transformation item")
    let i2 = reference(t.at(3), "transformation item")
    // Some writers cross the two items: where only the other representation lists one, it is
    // that one's.
    let (side1, side2) = (self.linked([r1]), self.linked([r2]))
    let only = (item : Int64) => {
      let on = (side : Array[Int64]) => {
        side.iter().any(r => self.reps.get(r) is Some(r) && r.0.contains(item))
      }
      match (on(side1), on(side2)) {
        (true, false) => 1
        (false, true) => 2
        _ => 0
      }
    }
    let (s1, s2) = (only(i1), only(i2))
    let (i1, i2) = if (s1 == 2 && s2 != 2) || (s2 == 1 && s1 != 1) {
      (i2, i1)
    } else {
      (i1, i2)
    }
    let (m1, m2) = (self.frame(i1, g1), self.frame(i2, g2))
    let (from, to) = if child.contains(r1) || !child.contains(r2) {
      (m1, m2)
    } else {
      (m2, m1)
    }
    guard matrix_back(from) is Some(back) else {
      raise Refused("singular transformation")
    }
    back.concat(to)
  }
  read() catch {
    e => {
      self.note(
        "component placement #\{relation}: \{e.message()} (placed at the origin)",
      )
      @geom.matrix_identity
    }
  }
}

///|
/// Every body, by the products first and then those in none.
fn Importer::walk(self : Importer) -> Unit raise StepError {
  let component : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  self.children.each((_, list) => {
    for usage in list {
      if self.ex.get(usage) is Some(e) && e.ref_at(4) is Some(c) {
        component.set(c, true)
      }
    }
  })
  let roots = self.ex.order.filter(id => {
    component.get(id) is None &&
    self.ex.get(id) is Some(e) &&
    (
      e.name() == "PRODUCT_DEFINITION" ||
      e.name() == "PRODUCT_DEFINITION_WITH_ASSOCIATED_DOCUMENTS"
    )
  })
  roots.sort()
  for pd in roots {
    self.product(pd, @geom.matrix_identity, "", [])
  }
  let loose = self.reps
    .to_array()
    .filter(r => {
      r.1.0
      .iter()
      .any(i => {
        self.used.get(i) is None &&
        self.ex.get(i) is Some(e) &&
        is_solid_item(e.name())
      })
    })
  loose.sort_by((a, b) => a.0.compare(b.0))
  if roots.is_empty() &&
    !loose.is_empty() &&
    self.ex.order
    .iter()
    .any(id => self.ex.get(id) is Some(e) && e.name() == "MAPPED_ITEM") {
    self.note(
      "The file has no product: each body is read once, where it is defined, not where it is used",
    )
  }
  for r in loose {
    let (items, context) = r.1
    for item in items {
      if self.used.get(item) is None {
        self.item(item, context, @geom.matrix_identity, "Import")
      }
    }
  }
  if self.used.length() > 0 {
    return
  }
  // Topology no representation lists.
  let contexts = self.ex.order.filter(id => {
    self.ex.get(id) is Some(e) && e.has("GEOMETRIC_REPRESENTATION_CONTEXT")
  })
  let context = if contexts is [c] { Some(c) } else { None }
  let referred : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  for id in self.ex.order {
    guard self.ex.get(id) is Some(e) else { continue }
    for r in e.records {
      if r.0.has_suffix("STYLED_ITEM") ||
        r.0 == "PRESENTATION_LAYER_ASSIGNMENT" ||
        r.0 == "INVISIBILITY" {
        continue
      }
      let refs = []
      for v in r.1 {
        refs_in(v, refs, 0)
      }
      for x in refs {
        referred.set(x, true)
      }
    }
  }
  for kind in [is_solid_item, is_shell, is_face] {
    let ids = self.ex.order.filter(id => {
      referred.get(id) is None && self.ex.get(id) is Some(e) && kind(e.name())
    })
    ids.sort()
    for id in ids {
      self.item(id, context, @geom.matrix_identity, "Import")
    }
  }
}

///|
/// A product where its assembly puts it, and all it is made of. `above` are the products it is
/// in.
fn Importer::product(
  self : Importer,
  pd : Int64,
  place : @geom.Matrix,
  _name : String,
  above : Array[Int64],
) -> Unit raise StepError {
  if above.length() > MAX_ASSEMBLY || above.contains(pd) {
    self.note(
      "assembly nested too deeply or recursive: some components were left out",
    )
    return
  }
  if !self.visit() {
    return
  }
  let name = self.product_name(pd)
  let own = self.shapes.get(pd).unwrap_or([])
  let here : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  for r in self.linked(own) {
    self.representation(r, place, name, here, 0)
  }
  let above = [..above, pd]
  for usage in self.children.get(pd).unwrap_or([]) {
    guard self.ex.get(usage) is Some(e) && e.ref_at(4) is Some(child) else {
      continue
    }
    let reps = self.linked(self.shapes.get(child).unwrap_or([]))
    let m = self.placement_of(usage, reps)
    self.product(child, m.concat(place), "", above)
  }
}

///|
/// Counts one more use of a product or representation.
fn Importer::visit(self : Importer) -> Bool {
  self.visits += 1
  if self.visits > MAX_VISITS {
    self.note(
      "more than \{MAX_VISITS} component instances: the rest are left out",
    )
    return false
  }
  true
}

///|
fn Importer::representation(
  self : Importer,
  rep : Int64,
  place : @geom.Matrix,
  name : String,
  here : @hashmap.HashMap[Int64, Bool],
  depth : Int32,
) -> Unit raise StepError {
  if depth > MAX_ASSEMBLY {
    self.note("mapped items nested too deeply")
    return
  }
  if !self.visit() {
    return
  }
  guard self.reps.get(rep) is Some((items, context)) else { return }
  for item in items {
    guard self.ex.get(item) is Some(e) else { continue }
    if is_solid_item(e.name()) {
      // (a mapped one is another body each time)
      if depth == 0 && here.get(item) is Some(_) {
        continue
      }
      here.set(item, true)
      self.item(item, context, place, name)
    } else if e.name() == "MAPPED_ITEM" {
      guard e.ref_at(1) is Some(map) &&
        self.ex.get(map) is Some(map) &&
        map.ref_at(0) is Some(origin) &&
        map.ref_at(1) is Some(source) &&
        e.ref_at(2) is Some(target) else {
        continue
      }
      let m = {
        let source_context = match self.reps.get(source) {
          Some(r) => r.1
          None => None
        }
        let from = self.frame(origin, self.geo(source_context)) catch {
          e => {
            self.note("mapped item #\{item}: \{e.message()}")
            continue
          }
        }
        let to = self.frame(target, self.geo(context)) catch {
          e => {
            self.note("mapped item #\{item}: \{e.message()}")
            continue
          }
        }
        guard matrix_back(from) is Some(back) else {
          self.note("mapped item #\{item}: singular transformation")
          continue
        }
        back.concat(to)
      }
      for r in self.linked([source]) {
        self.representation(r, m.concat(place), name, here, depth + 1)
      }
    } else if e.name().has_prefix("TESSELLATED_") {
      self.used.set(item, true)
      self.meshes.push((item, name))
    }
  }
}

///|
/// The bodies of one item, placed.
fn Importer::item(
  self : Importer,
  item : Int64,
  context : Int64?,
  place : @geom.Matrix,
  product : String,
) -> Unit {
  self.used.set(item, true)
  let key = (item, context.unwrap_or(-1L))
  let bodies = match self.bodies.get(key) {
    Some(b) => b
    None => {
      let b = self.bodies_of(item, context)
      self.bodies.set(key, b)
      b
    }
  }
  for b in bodies {
    let name = if says_nothing(b.name) { product } else { b.name }
    let at = self.parts.length() + self.left_out.length()
    if at >= MAX_BODIES {
      self.note("more than \{MAX_BODIES} bodies: the rest are left out")
      return
    }
    let own = match b.body {
      Ok(own) => own
      Err(why) => {
        self.left_out.push({ at, name, why, })
        continue
      }
    }
    self.faces += own.faces.length()
    if self.faces > MAX_PLACED_FACES {
      self.note("more than \{MAX_PLACED_FACES} faces: the rest are left out")
      return
    }
    let mut faces = b.faces
    let body = if place == @geom.matrix_identity {
      own
    } else {
      // A mirror image has its faces in an order of its own: each says which it was.
      let origins = Array::makei(own.faces.length(), i => {
        @primitives.FaceOrigin::Segment(loop_=i, segments=[])
      })
      let moved = @primitives.transform({ brep: own, origins, }, place) catch {
        e => {
          self.note("\{e_name(name, item)}: not imported: \{e}")
          self.left_out.push({ at, name, why: Refused(e.to_string()), })
          continue
        }
      }
      if !faces.is_empty() {
        let colors = Map::from_array(faces)
        faces = []
        for i, o in moved.origins {
          if o is Segment(loop_~, ..) && colors.get(loop_) is Some(c) {
            faces.push((i, c))
          }
        }
      }
      moved.brep
    }
    if b.lacking {
      self.lacking.push(self.parts.length())
    }
    self.parts.push({ name, body, color: b.color, faces, })
  }
}

///|
/// Reads the bodies an item is: one, or one for each shell of a surface model that has closed
/// and open ones.
fn Importer::bodies_of(
  self : Importer,
  item : Int64,
  context : Int64?,
) -> Array[Defined] {
  guard self.ex.get(item) is Some(e) else { return [] }
  let geo = self.geo(context)
  let name = text_of(e.at(0))
  let refs = (v : Val) => {
    let out = []
    refs_in(v, out, 0)
    out
  }
  let closed = (s : Int64) => {
    self.ex.get(s) is Some(s) && s.name().has_suffix("CLOSED_SHELL")
  }
  // The groups of shells, and what each is.
  let groups : Array[(Array[Int64], Kind)] = match e.name() {
    "MANIFOLD_SOLID_BREP" | "FACETED_BREP" => [(refs(e.at(1)), Solid)]
    "BREP_WITH_VOIDS" => [([..refs(e.at(1)), ..refs(e.at(2))], Solid)]
    "SHELL_BASED_SURFACE_MODEL" => {
      let shells = refs(e.at(1))
      let solid = shells.filter(closed)
      let open = shells.filter(s => !closed(s))
      if open.is_empty() {
        [(shells, if self.own { Sheets } else { Solids })]
      } else if solid.is_empty() {
        [(shells, Sheets)]
      } else {
        [
          ..solid.map(s => ([s], Kind::Solid)),
          ..open.map(s => ([s], Kind::Sheets)),
        ]
      }
    }
    n => [([item], if n.has_suffix("CLOSED_SHELL") { Solid } else { Sheets })]
  }
  let out = []
  for g in groups {
    let read = () => {
      if g.0.is_empty() || g.0.length() > @brep.MAX_SHELLS {
        raise Refused("\{g.0.length()} shells")
      }
      let shells = g.0.map(s => self.shell(s))
      geo.body(shells, g.1) catch {
        Refused(why) => geo.faces_of(shells, why)
        e => raise e
      }
    }
    let (notes, body, sources, lacking) = read() catch {
      e => {
        self.note("\{e_name(name, item)}: not imported: \{e.message()}")
        out.push(
          (
            { name, body: Err(e), color: None, faces: [], lacking: false, } :
            Defined),
        )
        continue
      }
    }
    for n in notes {
      self.note("\{e_name(name, item)}: \{n}")
    }
    let faces = []
    for i, f in sources {
      if self.colors.get(f) is Some(c) {
        faces.push((i, c))
      }
    }
    let color = match self.colors.get(item) {
      Some(c) => Some(c)
      None => if g.0 is [s, ..] { self.colors.get(s) } else { None }
    }
    out.push(({ name, body: Ok(body), color, faces, lacking, } : Defined))
  }
  out
}

///|
/// The body of `shells`, what was found of it, the file's face each of its faces is, and
/// whether it lacks some.
fn Geo::body(
  self : Geo,
  shells : Array[(Array[Int64], Bool)],
  kind : Kind,
) -> (Array[String], @brep.Brep, Array[Int64], Bool) raise StepError {
  let tolerance = match self.units.uncertainty {
    Some(t) => fmax(MIN_TOLERANCE, fmin(MAX_TOLERANCE, t))
    None => DEFAULT_TOLERANCE
  }
  // A tolerance that can't tell the ends of an edge apart gives way to the edge.
  let least = self.smallest(shells)
  let tolerance = if least < 2.0 * tolerance {
    fmax(MIN_TOLERANCE, 0.25 * least)
  } else {
    tolerance
  }
  let model = Model::new(self, tolerance)
  let (body, sources) = model.body(shells, kind)
  (model.said(), body, sources, false)
}

///|
/// As a surface, the faces that can be read of a body that can't for the reason `why`: the
/// others are damaged. Raises for one whose faces are all sound, or none.
fn Geo::faces_of(
  self : Geo,
  shells : Array[(Array[Int64], Bool)],
  why : String,
) -> (Array[String], @brep.Brep, Array[Int64], Bool) raise StepError {
  let lost = []
  let ids = []
  let sound = []
  for s in shells {
    let faces = s.0.filter(f => {
      try {
        self.body([([f], s.1)], Sheets) |> ignore
        true
      } catch {
        Refused(m) => {
          ids.push(f)
          lost.push(if m.has_prefix("face #") { m } else { "face #\{f}: \{m}" })
          false
        }
        e => raise e
      }
    })
    if !faces.is_empty() {
      sound.push((faces, s.1))
    }
  }
  if lost.is_empty() || sound.is_empty() {
    raise Refused(why)
  }
  let (notes, body, sources, _) = self.body(sound, Sheets) catch {
    _ => raise Refused(why)
  }
  let excluded = "not imported: excluded while recovering the remaining faces"
  let excluded = if ids is [f] {
    "face #\{f} \{excluded}"
  } else {
    let named = ids[:ids.length().min(10)].iter().map(f => "#\{f}").join(", ")
    let more = if ids.length() > 10 {
      " and \{ids.length() - 10} more"
    } else {
      ""
    }
    "\{ids.length()} faces \{excluded} (faces \{named}\{more})"
  }
  let said = ["imported as surfaces: \{why}", ..lost.map(m => "left out: \{m}")]
  ([..notes, excluded, ..said], body, sources, true)
}

///|
fn e_name(name : String, item : Int64) -> String {
  if name.is_empty() {
    "solid #\{item}"
  } else {
    "solid '\{name}'"
  }
}

///|
/// The faces a shell lists, and whether they are turned over.
fn Importer::shell(
  self : Importer,
  id : Int64,
) -> (Array[Int64], Bool) raise StepError {
  let e = self.ex.entity(id)
  let (e, turned) = match e.name() {
    "ORIENTED_CLOSED_SHELL" | "ORIENTED_OPEN_SHELL" => {
      let inner = self.ex.entity(reference(e.at(2), "oriented shell element"))
      (inner, !truth(e.at(3), "oriented shell orientation"))
    }
    _ => (e, false)
  }
  match e.name() {
    "CLOSED_SHELL" | "OPEN_SHELL" => {
      guard e.at(1) is List(list) else {
        raise Refused("shell #\{id} without faces")
      }
      if list.length() > MAX_FACES {
        raise Refused("more than \{MAX_FACES} faces")
      }
      (list.map(v => reference(v, "shell face")), turned)
    }
    n =>
      if is_face(n) {
        ([id], false)
      } else {
        raise NotCovered("not supported yet: shell \{n}")
      }
  }
}
