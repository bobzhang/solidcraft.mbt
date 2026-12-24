// Ported from crates/geom/src/drawing_detail.rs and drawing.view.detail of
// crates/engine/src/cmd/drawing_view.rs: a region of a view, drawn again at a scale of its own.

///|
/// The smallest a detail may be across on its paper, in millimetres.
const MIN_WINDOW_MM : Double = 0.01

///|
/// The gap between a view and a detail placed beside it, in millimetres on paper.
const DETAIL_GAP_MM : Double = 20.0

///|
/// The gap between a detail's outline on its parent and its letter, up and to the right of it.
const MARK_GAP_MM : Double = 2.0

///|
/// A circle, or a rectangle with its sides along x and y: the region a detail shows, in the
/// coordinates of its parent's plane, or the same on paper.
#derive(Eq, @debug.Debug)
pub(all) enum Region {
  Circle(centre~ : Vec2, radius~ : Double)
  Rectangle(min~ : Vec2, max~ : Vec2)
}

///|
fn detail_require(holds : Bool, why : String) -> Unit raise DrawingError {
  require(holds, "a detail view's boundary: \{why}")
}

///|
fn plane_point(p : Vec2) -> Bool {
  p.is_finite() && p.x.abs() <= MAX_NUMBER && p.y.abs() <= MAX_NUMBER
}

///|
/// The region once it is known to be one: finite, not empty, a rectangle's corners in order.
fn Region::checked(self : Region) -> Region raise DrawingError {
  match self {
    Circle(centre~, radius~) => {
      detail_require(
        plane_point(centre),
        "a detail's centre is finite and at most 1e12 mm from the plane's origin on each axis",
      )
      detail_require(
        finite(radius) && radius > 0.0 && radius <= MAX_NUMBER,
        "a detail's radius is above 0 and at most 1e12 mm",
      )
      self
    }
    Rectangle(min=a, max=b) => {
      detail_require(
        plane_point(a) && plane_point(b),
        "a detail's corners are finite and at most 1e12 mm from the plane's origin on each axis",
      )
      detail_require(
        a.x != b.x && a.y != b.y,
        "a detail's rectangle is wider and higher than 0",
      )
      Rectangle(
        min=vec2(fmin(a.x, b.x), fmin(a.y, b.y)),
        max=vec2(fmax(a.x, b.x), fmax(a.y, b.y)),
      )
    }
  }
}

///|
fn read_region(json : Json) -> Region raise DrawingError {
  let what = "a detail view's boundary"
  let (name, inner) = variant_of(json, what)
  let point = (json : Json) => {
    let v = as_numbers(json, 2, what)
    vec2(v[0], v[1])
  }
  match name {
    "circle" => {
      let fields = fields_of(inner, what, ["centre", "radius"])
      Circle(
        centre=point(needed(fields, "centre")),
        radius=as_number(needed(fields, "radius"), what),
      )
    }
    "rectangle" => {
      let fields = fields_of(inner, what, ["min", "max"])
      Rectangle(
        min=point(needed(fields, "min")),
        max=point(needed(fields, "max")),
      )
    }
    _ => damaged("unknown boundary of a detail view `\{name}`")
  }
}

///|
fn Region::to_json(self : Region) -> Json {
  let point = (p : Vec2) => Json::array([number(p.x), number(p.y)])
  match self {
    Circle(centre~, radius~) =>
      { "circle": { "centre": point(centre), "radius": number(radius) } }
    Rectangle(min~, max~) =>
      { "rectangle": { "min": point(min), "max": point(max) } }
  }
}

///|
fn Region::centre(self : Region) -> Vec2 {
  match self {
    Circle(centre~, ..) => centre
    Rectangle(min~, max~) => ({ min, max, } : Aabb2).center()
  }
}

///|
/// The box round it.
fn Region::bounds(self : Region) -> Aabb2 {
  match self {
    Circle(centre~, radius~) => {
      let r = vec2(radius, radius)
      { min: centre - r, max: centre + r, }
    }
    Rectangle(min~, max~) => { min, max, }
  }
}

///|
/// The region as a view's map puts it on paper: such a map never turns.
fn Region::mapped(self : Region, map : Similarity2) -> Region {
  match self {
    Circle(centre~, radius~) =>
      Circle(centre=map.apply(centre), radius=radius * map.scale)
    Rectangle(min~, max~) => {
      let (a, b) = (map.apply(min), map.apply(max))
      Rectangle(
        min=vec2(fmin(a.x, b.x), fmin(a.y, b.y)),
        max=vec2(fmax(a.x, b.x), fmax(a.y, b.y)),
      )
    }
  }
}

///|
/// Its outline, counter-clockwise.
fn Region::path(self : Region) -> Array[Seg2] {
  match self {
    Circle(centre~, radius~) =>
      [
        Arc(center=centre, radius~, start=0.0, sweep=PI),
        Arc(center=centre, radius~, start=PI, sweep=PI),
      ]
    Rectangle(min~, max~) => {
      let corners = [min, vec2(max.x, min.y), max, vec2(min.x, max.y)]
      Array::makei(4, i => Line(a=corners[i], b=corners[(i + 1) % 4]))
    }
  }
}

///|
/// Whether it has an area on paper and lies within the paper's coordinates.
fn Region::on_paper(self : Region) -> Bool {
  let { min, max, } = self.bounds()
  [min.x, min.y, max.x, max.y].iter().all(is_paper_coordinate) &&
  min.x < max.x &&
  min.y < max.y
}

///|
/// Whether it is wide and high enough to see at `scale`.
fn Region::fits(self : Region, scale : Scale) -> Bool {
  let size = match self {
    Circle(radius~, ..) => vec2(radius, radius).scale(2.0)
    Rectangle(min~, max~) => max - min
  }
  let size = size.scale(scale.factor())
  size.x >= MIN_WINDOW_MM && size.y >= MIN_WINDOW_MM
}

///|
/// The outline of a detail on its parent's paper, and the point `MARK_GAP_MM` from it up and to
/// the right, from where its letter goes on. None where the region doesn't fit either paper.
fn detail_mark(
  parent : ViewFrame,
  region : Region,
  scale : Scale,
) -> (Region, Vec2)? {
  let at = vec2(0.0, 0.0)
  let frame = ViewFrame::new(parent.basis, scale, region.centre(), at) catch {
    _ => return None
  }
  let outline = region.mapped(parent.map)
  let window = region.mapped(frame.map)
  if !outline.on_paper() ||
    !region.fits(scale) ||
    !window.on_paper() ||
    !((window.centre() - at).len() <= MIN_WINDOW_MM / 2.0) {
    return None
  }
  let way = from_angle(PI / 4.0)
  let to_edge = match outline {
    Circle(radius~, ..) => radius
    Rectangle(min~, max~) => {
      let half = (max - min).scale(0.5)
      fmin(half.x / way.x.abs(), half.y / way.y.abs())
    }
  }
  let anchor = outline.centre() + way.scale(to_edge + MARK_GAP_MM)
  if is_paper_coordinate(anchor.x) && is_paper_coordinate(anchor.y) {
    Some((outline, anchor))
  } else {
    None
  }
}

///|
/// The drawing with a detail of `region`, given in millimetres on the sheet, of view `parent`,
/// and the new view's id. Without a scale it is drawn twice as large as its parent, without a
/// place 20 mm to the right of it.
pub fn Drawing::add_detail(
  self : Drawing,
  parent : UInt64,
  region : Region,
  position : Vec2?,
  scale : Scale?,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.view(parent) is Some(from) else {
    raise Invalid("no view \{encode_id(parent)}")
  }
  self.can_project_from(parent)
  let resolved = self.resolve(parent)
  let own = self.source_bodies(resolved, () => Ok(bodies))
  let map = own.view_frame(resolved, self.view_centre(parent)).map
  let region = match region {
    Region::Circle(centre~, radius~) =>
      Region::Circle(centre=map.unapply(centre), radius=radius / map.scale)
    Rectangle(min~, max~) =>
      Rectangle(min=map.unapply(min), max=map.unapply(max))
  }
  let region = region.checked()
  let scale = match scale {
    Some(scale) => scale
    None => resolved.scale.doubled()
  }
  require(
    region.fits(scale),
    "a detail is at least 0.01 mm across on its paper: make the region or the scale larger",
  )
  let at = match position {
    Some(at) => at
    None => {
      let theirs = self.boundary(parent, bodies)
      let half = (b : Aabb2) => (b.max - b.min).scale(0.5).x
      let along = half(theirs) +
        DETAIL_GAP_MM +
        half(region.bounds()) * scale.factor()
      vec2(theirs.center().x + along, theirs.center().y)
    }
  }
  let id = self.new_id(ids)
  let kind : Json = {
    "detail": { "parent": id_json(parent), "boundary": region.to_json() },
  }
  let settings = { ..ViewSettings::none(), scale: Some(scale), }
  let made = self
    .with_views([
      view_json(id, from.sheet, kind, At(at), settings.write(Map([]))),
    ])
    .give_letter(id)
  let named = made.with_fields([
    (
      "views",
      made.changed_view(id, fields => {
        if fields.get("label") is Some(Object(label)) {
          let label = label.copy()
          label["words"] = "DETAIL"
          fields["label"] = Json::object(label)
        }
      }),
    ),
  ])
  (named, id)
}
