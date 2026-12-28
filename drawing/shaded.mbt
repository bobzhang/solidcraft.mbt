// Shaded views: crates/render/src/visual_style.rs, crates/engine/src/drawing_picture.rs and
// crates/engine/src/product_scene.rs. A shaded view has a picture of its bodies under its lines.

///|
/// How a view draws a model: its lines, its faces, or both.
#derive(Eq, @debug.Debug)
pub(all) enum VisualStyle {
  Visible
  VisibleHidden
  /// The shaded model without lines.
  Shaded
  /// The shaded model under its visible lines.
  ShadedVisible
  /// The shaded model under its visible and hidden lines.
  ShadedVisibleHidden
  /// The model in its colours without light, under its visible lines.
  UnlitVisible
}

///|
/// The style a design calls `name`.
pub fn VisualStyle::named(name : String) -> VisualStyle? {
  match name {
    "visible" => Some(Visible)
    "visible_hidden" => Some(VisibleHidden)
    "shaded" => Some(Shaded)
    "shaded_visible" => Some(ShadedVisible)
    "shaded_visible_hidden" => Some(ShadedVisibleHidden)
    "unlit_visible" => Some(UnlitVisible)
    _ => None
  }
}

///|
pub fn VisualStyle::name(self : VisualStyle) -> String {
  match self {
    Visible => "visible"
    VisibleHidden => "visible_hidden"
    Shaded => "shaded"
    ShadedVisible => "shaded_visible"
    ShadedVisibleHidden => "shaded_visible_hidden"
    UnlitVisible => "unlit_visible"
  }
}

///|
pub fn VisualStyle::is_shaded(self : VisualStyle) -> Bool {
  !(self is (Visible | VisibleHidden))
}

///|
pub fn VisualStyle::draws_hidden(self : VisualStyle) -> Bool {
  self is (VisibleHidden | ShadedVisibleHidden)
}

///|
/// The style nearest to it with hidden lines, or without.
fn VisualStyle::with_hidden(self : VisualStyle, hidden : Bool) -> VisualStyle {
  match (self, hidden) {
    (Visible | VisibleHidden, true) => VisibleHidden
    (Visible | VisibleHidden, false) => Visible
    (_, true) => ShadedVisibleHidden
    (ShadedVisibleHidden, false) => ShadedVisible
    (style, false) => style
  }
}

///|
/// Marks the picture under a view's top one, whose number is the view's own.
const UNDER : UInt64 = 0x5555_5555_5555_5555

///|
/// The colour of a body that nothing gives one.
let uncoloured : (Int32, Int32, Int32) = (176, 186, 198)

///|
/// The pictures a view draws, the lowest first, each as the part every body takes in it. The model
/// always hides reference parts behind it; they hide the model only when `hides_model`, and
/// otherwise have a picture of their own under it.
fn pictures_of(
  model : VisualStyle,
  parts : VisualStyle,
  hides_model : Bool,
  is_reference : Array[Bool],
) -> Array[Array[@pixels.Role]] {
  let paint = (style : VisualStyle) => {
    if style is UnlitVisible {
      @pixels.Role::Unlit
    } else {
      Painted
    }
  }
  let (own, theirs) = (paint(model), paint(parts))
  let picture = (part : (Bool) -> @pixels.Role) => is_reference.map(part)
  let pictures = match (model.is_shaded(), parts.is_shaded()) {
    (false, false) => []
    (true, true) if hides_model => [picture(r => if r { theirs } else { own })]
    (true, true) =>
      [
        picture(r => if r { theirs } else { Absent }),
        picture(r => if r { Absent } else { own }),
      ]
    (true, false) =>
      [
        picture(r => {
          if !r {
            own
          } else if hides_model {
            DepthOnly
          } else {
            Absent
          }
        }),
      ]
    (false, true) => [picture(r => if r { theirs } else { DepthOnly })]
  }
  pictures.filter(p => p.any(role => role is (Painted | Unlit)))
}

///|
/// A shaded view's picture before it has pixels.
priv struct Shading {
  solids : Array[@pixels.Solid]
  roles : Array[@pixels.Role]
  eye : @pixels.Eye
}

///|
/// Why a view shaded in part or whole can't be drawn, if it can't.
fn ResolvedView::unshaded(self : ResolvedView) -> Unit raise DrawingError {
  if !(self.style.is_shaded() || self.reference_style.is_shaded()) {
    return
  }
  require(
    self.breaks is None,
    "not supported yet: broken views draw lines only, not shading",
  )
  require(self.cut is None, "not supported yet: a shaded section view")
}

///|
/// Whether a finish of metal or roughness is among the design's looks.
fn has_finish(json : Json?) -> Bool {
  match json {
    Some(Object(fields)) =>
      (match fields.get("pbr") {
        Some(Object(_)) => true
        _ => false
      }) ||
      fields.values().any(v => has_finish(Some(v)))
    Some(Array(list)) => list.iter().any(v => has_finish(Some(v)))
    _ => false
  }
}

///|
/// The colour and opacity of a body made of a material of SolidCraft's library, from
/// crates/doc/embedded/assets/materials/library.rs. The default one gives none.
let library_looks : ReadOnlyArray[(String, (Int32, Int32, Int32), Double)] = [
  ("Steel", (158, 164, 172), 1.0),
  ("Stainless Steel", (186, 191, 198), 1.0),
  ("Aluminum", (204, 208, 214), 1.0),
  ("Brass", (208, 172, 88), 1.0),
  ("Copper", (204, 122, 80), 1.0),
  ("Titanium", (150, 148, 158), 1.0),
  ("Cast Iron", (104, 104, 110), 1.0),
  ("ABS Plastic", (222, 222, 216), 1.0),
  ("PLA", (110, 160, 222), 1.0),
  ("Nylon", (236, 230, 214), 1.0),
  ("Polycarbonate", (196, 216, 232), 1.0),
  ("Oak", (190, 146, 92), 1.0),
  ("Glass", (170, 208, 218), 0.25),
]

///|
/// A look as a design stores it; none when it isn't one.
fn look_of(value : Json?) -> @pixels.Look? {
  guard value is Some(Object(look)) &&
    look.get("color")
    is Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) else {
    return None
  }
  let part = (v : Double) => fmin(fmax(v, 0.0), 255.0).to_int()
  let opacity = match look.get("opacity") {
    Some(Number(x, ..)) if x >= 0.0 && x <= 1.0 => x
    _ => 1.0
  }
  Some({ color: (part(r), part(g), part(b)), opacity, })
}

///|
/// The looks that bodies without a colour of their own have from their materials, by the bodies'
/// names. A body whose material came with its file keeps the file's look.
fn material_looks(
  model : @build.Model,
  shown : Array[@build.Shown],
) -> Map[String, @pixels.Look] raise DrawingError {
  let out : Map[String, @pixels.Look] = Map([])
  guard model.setting("materials") is Some(Object(set)) && !set.is_empty() else {
    return out
  }
  let made = @inspect.Materials::of(model) catch {
    Refused(why) =>
      raise NotYet("the colours of the design's materials (\{why})")
  }
  let from_file = match model.setting("file_materials") {
    Some(Object(fields)) => fields
    _ => Map([])
  }
  let own = match model.setting("user_materials") {
    Some(Array(list)) => list
    _ => []
  }
  for body in shown {
    if body.color is Some(_) ||
      out.contains(body.name) ||
      from_file.contains(body.name) {
      continue
    }
    // The name is spelled as the library or the design has it.
    let (name, _) = made.body(body.name)
    let look : @pixels.Look? = match
      library_looks.iter().find_first(m => m.0 == name) {
      Some((_, color, opacity)) => Some({ color, opacity, })
      None =>
        match
          own
          .iter()
          .find_first(m => {
            m is Object(fields) &&
            fields.get("name") is Some(String(n)) &&
            n == name
          }) {
          Some(Object(fields)) => look_of(fields.get("appearance"))
          _ => None
        }
    }
    if look is Some(look) {
      out[body.name] = look
    }
  }
  out
}

///|
/// Whether each colour given to a face is sure to be on that face here: SolidCraft also looks among
/// the pieces of a cut face, and at the point where the colour was given.
fn faces_found(
  looks : Json?,
  shown : Array[@build.Shown],
) -> Unit raise DrawingError {
  guard looks is Some(Object(looks)) && looks.get("faces") is Some(Array(given)) else {
    return
  }
  let whole = (name : String) => {
    match name.split_once("#") {
      Some((stem, _)) => stem.to_owned()
      None => name
    }
  }
  for item in given {
    guard item is Object(fields) && fields.get("body") is Some(String(on)) else {
      continue
    }
    guard shown.iter().find_first(b => b.name == on) is Some(body) else {
      continue
    }
    let sure = match fields.get("name") {
      Some(String(name)) =>
        // Such names number what nothing else tells apart.
        !name.contains(":face:") &&
        !name.contains(":inner:") &&
        !name.contains(":blend:") &&
        body.faces.filter(f => whole(f.name) == whole(name)) is [one] &&
        one.name == name
      _ => false
    }
    if !sure {
      raise NotYet(
        "a shaded view of the body \"\{on}\": which of its faces a colour of its own is on",
      )
    }
  }
}

///|
/// The bodies as triangles where they stand, in their colours: the mesh the viewport shows.
fn Bodies::solids(self : Bodies) -> Array[@pixels.Solid] raise DrawingError {
  if self.meshes.val is Some(kept) {
    return kept
  }
  let root = design_root(self.model.design)
  if has_finish(root.get("appearances")) ||
    has_finish(root.get("user_materials")) {
    raise NotYet(
      "a shaded view of a design with a finish of metal or roughness",
    )
  }
  let shown = self.model.bodies()
  require(
    shown.length() == self.parts.length(),
    "the model changed while it was drawn",
  )
  faces_found(root.get("appearances"), shown)
  let made_of = material_looks(self.model, shown)
  // A part placed more than once has one mesh.
  let made : Array[(@brep.Brep, @tess.BodyMesh)] = []
  let solids = []
  for i, body in shown {
    if body.holes is Some(_) {
      raise NotYet("a shaded view of the perforated sheet \"\{body.name}\"")
    }
    let brep = self.parts[i].shape.brep
    let mesh = match made.iter().find_first(m => physical_equal(m.0, brep)) {
      Some((_, mesh)) => mesh
      None => {
        let mesh = @tess.tessellate(brep, Display(Normal)) catch {
          e =>
            raise NotYet(
              "a shaded view of the body \"\{body.name}\" (\{e.message()})",
            )
        }
        made.push((brep, mesh))
        mesh
      }
    }
    let place = body.place
    let looks : Map[Int32, @pixels.Look] = Map([])
    for one in body.face_looks {
      let (face, color, opacity) = one
      looks[face] = { color, opacity, }
    }
    solids.push(
      (
        {
          positions: mesh.positions.map(p => place.point(p)),
          normals: mesh.normals.map(n => place.vector(n)),
          triangles: mesh.triangles,
          faces: mesh.face_of_triangle,
          look: match (body.color, made_of.get(body.name)) {
            (None, Some(look)) => look
            (color, _) =>
              { color: color.unwrap_or(uncoloured), opacity: body.opacity, }
          },
          face_looks: looks,
        } : @pixels.Solid),
    )
  }
  self.meshes.val = Some(solids)
  solids
}

///|
/// The pictures of view `id`, its middle at `centre`, the lowest first.
fn Bodies::shadings(
  self : Bodies,
  id : UInt64,
  view : ResolvedView,
  centre : Vec2,
  dpi : Double,
) -> Array[Item] raise DrawingError {
  // A flat pattern view draws only lines.
  if view.flat is Some(_) {
    return []
  }
  let pictures = pictures_of(
    view.style,
    view.reference_style,
    view.reference.hides_model,
    self.bodies.map(b => b.reference),
  )
  if pictures.is_empty() {
    return []
  }
  let solids = self.solids()
  let frame = self.view_frame(view, centre)
  let { origin, x, y, } = frame.basis
  let eye : @pixels.Eye = {
    origin,
    x,
    y,
    scale: frame.scale.factor(),
    shift: frame.to_paper(origin),
  }
  let rect = frame.boundary(self.shown_box(view))
  let clip = view.detail.map(detail => detail.0.mapped(frame.map))
  let last = pictures.length() - 1
  Array::makei(pictures.length(), i => {
    Picture({
      source: if i == last {
        id
      } else {
        id ^ UNDER
      },
      named: id,
      rect,
      dpi,
      clip,
      content: Shaded({ solids, roles: pictures[i], eye, }),
    })
  })
}
