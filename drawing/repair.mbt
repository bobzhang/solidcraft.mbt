// Ported from `repair`, `attach`, `slot` and `Slot::take` in
// crates/engine/src/cmd/drawing_dimension.rs, and `repair` in drawing_balloon.rs: a new pick for a
// reference that no longer finds what it names, or for one that does.

///|
/// Which of a dimension's references.
#derive(Eq, @debug.Debug)
pub(all) enum DimensionSlot {
  A
  B
  Edge
  Face
  Origin
  /// One of a chain's points or a set's targets, from 0.
  Point(Int32)
}

///|
/// A reference of a dimension that finds nothing, or several things.
pub struct LostEnd {
  slot : DimensionSlot
  /// What is to be picked for it: `corner`, `edge`, `face` or `axis`.
  takes : String
  why : String
}

///|
/// What a slot holds.
priv enum Slot {
  AtPoint(ModelPoint)
  OnEdge(ModelEdge)
  OnFace(ModelEdge)
  OnLine(ModelLine)
}

///|
fn Slot::takes(self : Slot) -> String {
  match self {
    AtPoint(_) => "corner"
    OnEdge(_) | OnLine(Edge(_)) => "edge"
    OnFace(_) => "face"
    OnLine(Axis(_)) => "axis"
  }
}

///|
fn Measures::slots(self : Measures) -> Array[(DimensionSlot, Slot)] {
  let numbered = (points : Array[ModelPoint]) => {
    points.mapi((i, p) => (DimensionSlot::Point(i), Slot::AtPoint(p)))
  }
  match self {
    Linear(a, b, _, ..) => [(A, AtPoint(a)), (B, AtPoint(b))]
    Length(edge, _, ..) | Radial(edge, ..) => [(Edge, OnEdge(edge))]
    Angle(a, b, ..) => [(A, OnLine(a)), (B, OnLine(b))]
    Chain(points, _) => numbered(points)
    Baseline(origin, targets, _) | Ordinate(origin, targets, _) =>
      [(Origin, AtPoint(origin)), ..numbered(targets)]
    Cylinder(face) | Sphere(face) | Cone(face) | Torus(face) =>
      [(Face, OnFace(face))]
    Outlines(a, b, _) => [(A, OnFace(a.face)), (B, OnFace(b.face))]
    Faces(a, b, _) => [(A, OnFace(a)), (B, OnFace(b))]
    // A flat's places are found again by where they lie, never repaired by a pick.
    FlatDistance(_, _, _, _) | FlatLength(_, _, _) | FlatRadial(_, _, ..) => []
  }
}

///|
/// The slots a dimension has, for a message.
fn Measures::slots_told(self : Measures) -> String {
  match self {
    Linear(_, _, _, ..) => "`a` and `b`, its corners"
    Length(_, _, ..) | Radial(_, ..) => "`edge`"
    Angle(_, _, ..) => "`a` and `b`, its lines"
    Chain(points, _) => "its points, 0 to \{points.length() - 1}"
    Baseline(_, targets, _) | Ordinate(_, targets, _) =>
      "`origin`, and its targets, 0 to \{targets.length() - 1}"
    Cylinder(_) | Sphere(_) | Cone(_) | Torus(_) => "`face`"
    Outlines(_, _, _) | Faces(_, _, _) => "`a` and `b`, its faces"
    FlatDistance(_, _, _, _) | FlatLength(_, _, _) | FlatRadial(_, _, ..) =>
      "none: a flat pattern dimension finds its places by where they lie on the flat; add a new one instead"
  }
}

///|
/// The dimension with another reference in one of its slots.
fn Measures::with_slot(
  self : Measures,
  slot : DimensionSlot,
  now : Slot,
) -> Measures? {
  let put = (points : Array[ModelPoint], i : Int32, p : ModelPoint) => {
    points.mapi((k, old) => if k == i { p } else { old })
  }
  match (self, slot, now) {
    (Linear(_, b, way, as_model~), A, AtPoint(p)) =>
      Some(Linear(p, b, way, as_model~))
    (Linear(a, _, way, as_model~), B, AtPoint(p)) =>
      Some(Linear(a, p, way, as_model~))
    (Length(_, way, as_model~), Edge, OnEdge(e)) =>
      Some(Length(e, way, as_model~))
    (Radial(_, diameter~), Edge, OnEdge(e)) => Some(Radial(e, diameter~))
    (Angle(_, b, as_model~, other_side~), A, OnLine(l)) =>
      Some(Angle(l, b, as_model~, other_side~))
    (Angle(a, _, as_model~, other_side~), B, OnLine(l)) =>
      Some(Angle(a, l, as_model~, other_side~))
    (Chain(points, way), Point(i), AtPoint(p)) =>
      Some(Chain(put(points, i, p), way))
    (Baseline(_, targets, way), Origin, AtPoint(p)) =>
      Some(Baseline(p, targets, way))
    (Baseline(origin, targets, way), Point(i), AtPoint(p)) =>
      Some(Baseline(origin, put(targets, i, p), way))
    (Ordinate(_, targets, way), Origin, AtPoint(p)) =>
      Some(Ordinate(p, targets, way))
    (Ordinate(origin, targets, way), Point(i), AtPoint(p)) =>
      Some(Ordinate(origin, put(targets, i, p), way))
    (Cylinder(_), Face, OnFace(f)) => Some(Cylinder(f))
    (Sphere(_), Face, OnFace(f)) => Some(Sphere(f))
    (Cone(_), Face, OnFace(f)) => Some(Cone(f))
    (Torus(_), Face, OnFace(f)) => Some(Torus(f))
    (Outlines(a, b, way), A, OnFace(f)) =>
      Some(Outlines({ ..a, face: f, }, b, way))
    (Outlines(a, b, way), B, OnFace(f)) =>
      Some(Outlines(a, { ..b, face: f, }, way))
    (Faces(_, b, way), A, OnFace(f)) => Some(Faces(f, b, way))
    (Faces(a, _, way), B, OnFace(f)) => Some(Faces(a, f, way))
    _ => None
  }
}

///|
/// Why a reference finds nothing or several things; None when it finds the one it names, or this
/// port can't tell.
fn Bodies::lost(
  self : Bodies,
  slot : Slot,
  view : ResolvedView,
  along : Vec3?,
) -> String? {
  let why = try {
    match slot {
      AtPoint(point) => ignore(self.point(point, along?, view~))
      OnEdge(edge) | OnLine(Edge(edge)) =>
        if !self.edges(edge).whole {
          raise several(edge.name)
        }
      OnFace(face) | OnLine(Axis(face)) => ignore(self.faces_of(face))
    }
    return None
  } catch {
    e => e
  }
  guard why is Invalid(text) && finds_not_one(text) else { return None }
  Some(text)
}

///|
/// Whether a reason says that a reference finds nothing, or several things.
fn finds_not_one(text : String) -> Bool {
  text.contains("in several pieces now") ||
  text.contains("meet twice") ||
  text.contains("no longer") ||
  text.contains("made by another feature")
}

///|
fn Measures::way(self : Measures) -> Way? {
  match self {
    Linear(_, _, way, ..)
    | Chain(_, way)
    | Baseline(_, _, way)
    | Ordinate(_, _, way) => Some(way)
    _ => None
  }
}

///|
fn Drawing::stored_dimension(
  self : Drawing,
  id : UInt64,
) -> Dimension raise DrawingError {
  guard self
    .stored("dimensions")
    .iter()
    .find_first(d => stored_id(d) == Some(id))
    is Some(json) else {
    raise Invalid("the drawing has no dimension \{encode_id(id)}")
  }
  Dimension::read(json)
}

///|
/// The references of a dimension that a new pick can repair: those that find nothing or several
/// things. None are given for one whose steps are suppressed or failed only in words; it comes back
/// with them.
pub fn Drawing::lost_ends(
  self : Drawing,
  id : UInt64,
  bodies : Bodies,
) -> Array[LostEnd] raise DrawingError {
  let d = self.stored_dimension(id)
  let view = self.resolve(d.view)
  let bodies = self.source_bodies(view, () => Ok(bodies))
  let along = match d.kind.way() {
    Some(way) => way.on_view(view.basis)
    None => None
  }
  let out = []
  for one in d.kind.slots() {
    let (slot, holds) = one
    if bodies.lost(holds, view, along) is Some(why) {
      out.push({ slot, takes: holds.takes(), why, })
    }
  }
  out
}

///|
/// The drawing with `picked` in a slot of dimension `id` that finds nothing, or several things. Its
/// id, place and settings stay.
pub fn Drawing::repair_dimension(
  self : Drawing,
  id : UInt64,
  slot : DimensionSlot,
  picked : Picked,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  let known = self.to_be_picked_again(id, bodies)
  if !physical_equal(known, self) {
    return known.repair_dimension(id, slot, picked, bodies)
  }
  let d = self.stored_dimension(id)
  let view = self.resolve(d.view)
  let bodies = self.source_bodies(view, () => Ok(bodies))
  guard d.kind.slots().iter().find_first(s => s.0 == slot) is Some((_, old)) else {
    raise Invalid("this dimension's slots are \{d.kind.slots_told()}")
  }
  let along = match d.kind.way() {
    Some(way) => way.on_view(view.basis)
    None => None
  }
  if bodies.lost(old, view, along) is None {
    raise Invalid(
      "this reference still finds what it names: only a lost or ambiguous one is repaired",
    )
  }
  let now = bodies.taking(old, d.kind, picked, view)
  now.on_part_of(old)
  guard d.kind.with_slot(slot, now) is Some(kind) else {
    raise Invalid("this dimension's slots are \{d.kind.slots_told()}")
  }
  if kind is Outlines(a, b, _) && bodies.one_barrel(a.face, b.face) {
    raise Invalid(
      "both silhouettes would be on one cylinder: its diameter is a dimension of its own (add one)",
    )
  }
  // Another reference may still be lost: then this one alone is put right.
  let others = kind
    .slots()
    .iter()
    .any(s => s.0 != slot && bodies.lost(s.1, view, along) is Some(_))
  let found = if others {
    None
  } else {
    let found = bodies.read_anew({ ..d, kind, }, view)
    Some(found)
  }
  self.changed_dimension(id, record => {
    record["kind"] = kind.to_json()
    if found is Some(found) {
      record["last_good"] = number(found.value)
    }
  })
}

///|
/// The drawing with a slot of dimension `id` put onto `picked`, which it may also find now. Its id,
/// view, place and settings stay. A length has slots `A` and `B` as well, its first and second end:
/// a corner there makes it a distance between two corners, measured the way the length was.
pub fn Drawing::attach_dimension(
  self : Drawing,
  id : UInt64,
  slot : DimensionSlot,
  picked : Picked,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  let known = self.to_be_picked_again(id, bodies)
  if !physical_equal(known, self) {
    return known.attach_dimension(id, slot, picked, bodies)
  }
  let d = self.stored_dimension(id)
  let view = self.resolve(d.view)
  let bodies = self.source_bodies(view, () => Ok(bodies))
  let kind = match (d.kind, slot) {
    (Length(edge, way, as_model~), A | B) => {
      guard picked.what is (Point(_) | Round(_, ..)) else {
        raise Invalid("a length's ends `a` and `b` take a corner or a centre")
      }
      bodies.from_corner(
        view,
        edge,
        way,
        picked.corner(),
        first=slot is A,
        as_model~,
      )
    }
    (kind, _) => {
      guard kind.slots().iter().find_first(s => s.0 == slot) is Some((_, old)) else {
        raise Invalid("this dimension's slots are \{kind.slots_told()}")
      }
      guard kind.with_slot(slot, bodies.taking(old, kind, picked, view))
        is Some(kind) else {
        raise Invalid("this dimension's slots are \{kind.slots_told()}")
      }
      match kind {
        Outlines(a, b, _) if bodies.one_barrel(a.face, b.face) =>
          Cylinder(a.face)
        kind => kind
      }
    }
  }
  let found = bodies.read_anew({ ..d, kind, }, view)
  self.changed_dimension(id, record => {
    record["kind"] = kind.to_json()
    record["last_good"] = number(found.value)
  })
}

///|
/// A face that fits a slot of a dimension.
pub struct FittingFace {
  /// The body it is on and its name there.
  body : String
  name : String
  /// What the dimension would read with it: millimetres, or radians for an angle.
  value : Double
  /// Its edges on the sheet, to show it by.
  lines : Array[Array[Vec2]]
  /// For `repair_dimension` and `attach_dimension`.
  picked : Picked
}

///|
/// The faces that dimension `id` can measure to in a slot that takes a face or an axis: round ones
/// and flat ones, seen or hidden, on the part the reference is on. None while another of its
/// references is lost, as nothing can be measured then.
pub fn Drawing::faces_for(
  self : Drawing,
  id : UInt64,
  slot : DimensionSlot,
  bodies : Bodies,
) -> Array[FittingFace] raise DrawingError {
  let d = self.stored_dimension(id)
  let view = self.resolve(d.view)
  let bodies = self.source_bodies(view, () => Ok(bodies))
  guard d.kind.slots().iter().find_first(s => s.0 == slot) is Some((_, old)) else {
    raise Invalid("this dimension's slots are \{d.kind.slots_told()}")
  }
  guard old is (OnFace(_) | OnLine(Axis(_))) else {
    raise Invalid("this reference is no face: pick what it names on the view")
  }
  let frame = bodies.view_frame(view, self.view_centre(d.view))
  let out = []
  for part in bodies.parts {
    guard part.path == old.path() && part.own.shape.brep is Some(brep) else {
      continue
    }
    let named = bodies.named(part) catch { _ => continue }
    let done : Set[String] = Set([])
    for i in 0..<brep.faces.length() {
      let name = part.own.shape.faces[i].name
      guard done.insert_and_check(name) else { continue }
      let face : ModelEdge = {
        body: part.name,
        feature: part.feature,
        name,
        path: part.path,
      }
      let now = if old is OnFace(_) { OnFace(face) } else { OnLine(Axis(face)) }
      guard d.kind.with_slot(slot, now) is Some(kind) &&
        !(kind is Outlines(a, b, _) && bodies.one_barrel(a.face, b.face)) else {
        continue
      }
      let found = bodies.read_anew({ ..d, kind, }, view) catch { _ => continue }
      let (_, _, pieces) = bodies.faces_of(face) catch { _ => continue }
      let lines = []
      for e, edge in brep.edges {
        if edge.uses.iter().any(u => pieces.contains(u.face)) {
          lines.push(
            named
            .points(e, PICK_STEPS)
            .map(p => frame.to_paper(part.place.point(p))),
          )
        }
      }
      let line = lines.get(0).unwrap_or([])
      out.push({
        body: part.name,
        name,
        value: found.value,
        lines,
        picked: { what: ByFace(face), line, kind: "face", },
      })
    }
  }
  out
}

///|
/// What a dimension with a new reference reads. Edges of like names must be told apart by that
/// value, as they will be when it is read again.
fn Bodies::read_anew(
  self : Bodies,
  d : Dimension,
  view : ResolvedView,
) -> Measured raise DrawingError {
  let found = self.measured_as_named(d, view)
  self.check_anchors(d.id, d.kind, found, view)
  ignore(self.measured({ ..d, last_good: Some(found.value), }, view))
  found
}

///|
/// A length with one end at another corner: the distance from the corner at its other end, the way
/// it was measured.
fn Bodies::from_corner(
  self : Bodies,
  view : ResolvedView,
  edge : ModelEdge,
  way : Way,
  corner : ModelPoint,
  first~ : Bool,
  as_model~ : Bool,
) -> Measures raise DrawingError {
  let found = self.edges(edge)
  guard found.whole &&
    found.named.ends(found.pieces[0]) is Some((start, end)) &&
    straight(found.points(found.pieces[0])) is Some(_) else {
    raise Invalid(
      "the end this length keeps isn't a corner: add a dimension between two corners",
    )
  }
  let kept = if first { end } else { start }
  guard corners_of(found.named)
    .iter()
    .find_first(c => c.0.dist(kept) <= point_tolerance(kept))
    is Some((_, edges)) &&
    found.part.corner_of(found.named, edges) is Some(kept) else {
    raise Invalid(
      "the end this length keeps isn't a corner: add a dimension between two corners",
    )
  }
  let way = if way is Aligned && !as_model {
    // Along the line its view showed.
    let on = (p : Vec3) => to_local(view.basis, found.part.place.point(p))
    Along(on(end) - on(start))
  } else {
    way
  }
  if first {
    Linear(corner, kept, way, as_model~)
  } else {
    Linear(kept, corner, way, as_model~)
  }
}

///|
/// Whether two faces lie on one cylinder of a body.
fn Bodies::one_barrel(self : Bodies, a : ModelEdge, b : ModelEdge) -> Bool {
  if a.body != b.body || a.feature != b.feature || a.path != b.path {
    return false
  }
  try {
    let ((part, brep, i), (_, _, j)) = (self.faces_of(a), self.faces_of(b))
    match (barrel_of(brep.faces[i[0]]), barrel_of(brep.faces[j[0]])) {
      (Some(x), Some(y)) =>
        x.same(y, surface_tolerance(self.named(part).size()))
      _ => false
    }
  } catch {
    _ => false
  }
}

///|
/// What is picked, for slot `old` of `kind`: for one of two faces with a distance between them, the
/// flat face seen from its side that a straight edge shows.
fn Bodies::taking(
  self : Bodies,
  old : Slot,
  kind : Measures,
  picked : Picked,
  view : ResolvedView,
) -> Slot raise DrawingError {
  if kind is Faces(_, _, _) && picked.what is Straight(edge, _) {
    OnFace(self.face_from_side(edge, view))
  } else {
    old.taking(picked)
  }
}

///|
/// The one flat face beside `edge` that the view sees exactly from its side.
fn Bodies::face_from_side(
  self : Bodies,
  edge : ModelEdge,
  view : ResolvedView,
) -> ModelEdge raise DrawingError {
  let sight = view.basis.x.cross(view.basis.y)
  let found = []
  for name in faces_of_edge(edge.name) {
    let face = { ..edge, name, }
    let (part, brep, pieces) = self.faces_of(face) catch { _ => continue }
    guard pieces is [i] &&
      brep.faces[i].surface is Plane(u_axis~, v_axis~, ..) &&
      part.place.vector(u_axis.cross(v_axis)).normalized() is Some(normal) else {
      continue
    }
    if normal.dot(sight).abs() <= PARALLEL {
      found.push(face)
    }
  }
  guard found is [face] else {
    raise Invalid(
      "this reference is a face: pick an edge where a flat face is seen from its side",
    )
  }
  face
}

///|
/// What is picked, as a reference of this one's kind.
fn Slot::taking(self : Slot, picked : Picked) -> Slot raise DrawingError {
  match (self, picked.what) {
    (AtPoint(_), Point(p)) => AtPoint(p)
    (OnEdge(_), Straight(e, _) | Round(e, ..) | Curved(e)) => OnEdge(e)
    (OnLine(Edge(_)), Straight(e, _) | Round(e, ..) | Curved(e)) =>
      OnLine(Edge(e))
    (OnFace(_), Side(o)) => OnFace(o.face)
    (OnFace(_), ByFace(face)) => OnFace(face)
    (OnLine(Axis(_)), ByFace(face)) => OnLine(Axis(face))
    (OnLine(Axis(_)), Side(o)) => OnLine(Axis(o.face))
    (AtPoint(_), _) => raise Invalid("this reference is a corner: pick one")
    (OnEdge(_) | OnLine(Edge(_)), _) =>
      raise Invalid("this reference is an edge: pick one")
    (OnFace(_), _) =>
      raise Invalid("this reference is a round face: pick its outline")
    (OnLine(Axis(_)), _) =>
      raise Invalid(
        "this reference is an axis: pick the outline of its cylinder",
      )
  }
}

///|
fn Slot::on_part_of(self : Slot, old : Slot) -> Unit raise DrawingError {
  require(
    self.path() == old.path(),
    "the pick is on another part than the reference was: add a new one",
  )
}

///|
fn Slot::path(self : Slot) -> Array[UInt64] {
  match self {
    AtPoint({ found: Some(Sharp(a, _)), .. }) => OnLine(a).path()
    AtPoint({ found: Some(Crossing(edge, _)), .. }) => edge.path
    AtPoint(p) => p.path
    OnEdge(e) | OnFace(e) | OnLine(Edge(e) | Axis(e)) => e.path
  }
}

///|
/// The balloons whose edge is gone or found several times, in the order of their ids, each with why:
/// those `repair_balloon` takes. One on a view that can't be read is left out.
pub fn Drawing::lost_balloons(
  self : Drawing,
  bodies : Bodies,
) -> Array[(UInt64, String)] raise DrawingError {
  let out = []
  for item in self.stored("balloons") {
    guard stored_id(item) is Some(id) else { continue }
    let balloon = Balloon::read(item)
    let view = self.resolve(balloon.view) catch { _ => continue }
    let bodies = self.source_bodies(view, () => Ok(bodies)) catch {
      _ => continue
    }
    if bodies.lost(OnEdge(balloon.edge), view, None) is Some(why) {
      out.push((id, why))
    }
  }
  out
}

///|
/// The drawing with `picked`, an edge of a part, as what balloon `id` points at, which it no longer
/// finds or finds several times.
pub fn Drawing::repair_balloon(
  self : Drawing,
  id : UInt64,
  picked : Picked,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  let items = self.stored("balloons")
  guard items.search_by(item => stored_id(item) == Some(id)) is Some(i) &&
    items[i] is Object(fields) else {
    raise Invalid("the drawing has no balloon \{encode_id(id)}")
  }
  let balloon = Balloon::read(items[i])
  let view = self.resolve(balloon.view)
  let bodies = self.source_bodies(view, () => Ok(bodies))
  let old = OnEdge(balloon.edge)
  if bodies.lost(old, view, None) is None {
    raise Invalid(
      "this reference still finds what it names: only a lost or ambiguous one is repaired",
    )
  }
  let now = old.taking(picked)
  now.on_part_of(old)
  guard now is OnEdge(edge) else {
    raise Invalid("this reference is an edge: pick one")
  }
  let fields = fields.copy()
  fields["edge"] = edge.to_json()
  items[i] = Json::object(fields)
  self.with_fields([("balloons", Json::array(items))])
}
