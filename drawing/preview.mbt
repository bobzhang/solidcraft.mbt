// Ported from crates/engine/src/cmd/drawing_scene.rs (drawing.status), drawing_view.rs
// (drawing.view.projection_for) and drawing_break.rs (drawing.break.preview): what stands on a
// drawing, and what a view or a break would be before it is made.

///|
/// The furthest a point is asked after from a view's centre, on paper.
const MAX_OFFSET_MM : Double = 10_000.0

///|
/// How a view or a dimension stands with the model.
pub struct Standing {
  id : UInt64
  sheet : UInt64
  /// Of a view: `current`, `placeholder` (it has nothing to show) or `failed`. Of a dimension: `ok`,
  /// `overridden`, `ambiguous`, `suppressed`, `lost` or `unmeasurable`. Of either `not_covered_here`
  /// where this port can't draw or tell it.
  status : String
  why : String?
}

///|
/// How each view and each dimension of the sheets in `pictures` stands, as they are shown.
pub fn Drawing::status(
  self : Drawing,
  pictures : Array[SheetPicture],
  model : @build.Model,
) -> (Array[Standing], Array[Standing]) raise DrawingError {
  let steps = Steps::of(model)
  let views = []
  let dimensions = []
  let sheet_of = (view : UInt64) => self.view(view).map(v => v.sheet)
  for picture in pictures {
    for one in picture.views {
      guard sheet_of(one.id) is Some(sheet) else { continue }
      let status = match one.failed {
        None => "current"
        Some(NotYet(_)) => "not_covered_here"
        Some(why) if is_empty_view(why) => "placeholder"
        Some(_) => "failed"
      }
      views.push({
        id: one.id,
        sheet,
        status,
        why: one.failed.map(e => e.message()),
      })
    }
    for record in self.stored("dimensions") {
      guard stored_id(record) is Some(id) &&
        record is Object({ "view": String(on), .. }) &&
        decode_id(on) is Some(view) &&
        picture.views.iter().any(v => v.id == view) &&
        sheet_of(view) is Some(sheet) else {
        continue
      }
      let out = picture.unshown.iter().find_first(u => u.id == id)
      let (status, why) = match (out, record) {
        (Some(one), _) => {
          let (kind, text) = steps.stands(one.why, record)
          (kind.name(), Some(text))
        }
        (None, Object({ "override_text": String(text), .. })) if !text_pieces(
            text,
          ).contains(None) => ("overridden", None)
        _ if picture.dimensions.iter().any(d => d.id == id) => ("ok", None)
        _ => ("not_covered_here", Some("its view isn't drawn"))
      }
      dimensions.push({ id, sheet, status, why, })
    }
  }
  (views, dimensions)
}

///|
/// The view that a place beside a view would make.
pub struct ProjectionFor {
  beside : Beside
  /// Whether it is lined up with its parent, as one on a side is.
  lined_up : Bool
  /// The named view it shows, when it is one.
  named : NamedView?
  /// Its line of sight, and its own axes in the model.
  looks : Vec3
  x : Vec3
  y : Vec3
  scale : Scale
}

///|
/// The view that `add_projected` would make from view `parent` for a place `offset` from its centre;
/// refused where it makes none, as on the centre itself.
pub fn Drawing::projection_for(
  self : Drawing,
  parent : UInt64,
  offset : Vec2,
  axonometry~ : Axonometry = Isometric,
) -> ProjectionFor raise DrawingError {
  guard self.view(parent) is Some(from) else {
    raise Invalid("no view \{encode_id(parent)}")
  }
  require(
    finite(offset.x) &&
    finite(offset.y) &&
    offset.x.abs() <= MAX_OFFSET_MM &&
    offset.y.abs() <= MAX_OFFSET_MM,
    "a place beside a view is at most 10000 mm either way",
  )
  self.can_project_from(parent)
  guard Beside::of_offset(offset) is Some(beside) else {
    raise Invalid("on the parent's centre")
  }
  let id = self.new_id(IdSource::seeded(1UL))
  let staged = self.with_views([
    view_json(
      id,
      from.sheet,
      match beside {
        Side(_) => beside.kind_json(parent, Isometric)
        Diagonal(_, _) => beside.kind_json(parent, axonometry)
      },
      match beside {
        Side(_) => Aligned(0.0)
        Diagonal(_, _) => At(vec2(0.0, 0.0))
      },
      Json::object(Map([])),
    ),
  ])
  let view = staged.resolve(id)
  let basis = view.basis
  {
    beside,
    lined_up: beside is Side(_),
    named: named_views
    .iter()
    .find_first(v => {
      let own = v.basis()
      own.x == basis.x && own.y == basis.y && own.origin == basis.origin
    }),
    looks: basis.y.cross(basis.x),
    x: basis.x,
    y: basis.y,
    scale: view.scale,
  }
}

///|
/// What breaks do to straight lines of a view, before they are made.
pub struct BreakPreview {
  /// Across the break lines, and along what the picture is shortened.
  normal : Vec2
  axis : Vec2
  /// How much shorter the picture is on paper.
  shortening_mm : Double
  /// Joined and in order along the normal.
  bands : Array[Band]
  /// Where the two lines of each stand on paper, along the normal.
  gaps : Array[(Double, Double)]
  /// What is left of the lines, on paper.
  lines : Array[(Vec2, Vec2)]
  /// Where the paper points lie on the view's plane; None in a gap.
  points : Array[Vec2?]
}

///|
/// What these breaks do at `scale`: to `lines` of a view's plane in model millimetres, and to places
/// on paper, both from the plane's origin.
pub fn ViewBreaks::preview(
  self : ViewBreaks,
  scale : Scale,
  lines~ : Array[(Vec2, Vec2)] = [],
  points~ : Array[Vec2] = [],
) -> BreakPreview raise DrawingError {
  require(lines.length() <= 2000, "lines exceeds its 2000 record limit")
  require(points.length() <= 2000, "paper_points exceeds its 2000 record limit")
  let map = self.map(scale)
  let left = []
  for line in lines {
    for piece in map.line(line.0, line.1) {
      require(left.length() < 20_000, "more than 20,000 output pieces")
      left.push(piece)
    }
  }
  {
    normal: map.normal,
    axis: map.axis,
    shortening_mm: map.shortening(),
    bands: map.bands.copy(),
    gaps: map.paper_gaps(),
    lines: left,
    points: points.map(p => map.on_model(p)),
  }
}
