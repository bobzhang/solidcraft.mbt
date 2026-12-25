// Adding, changing and removing centre marks, centre lines and pitch circles, as
// crates/engine/src/cmd/drawing_centre_mark.rs, drawing_centre_line.rs, drawing_centre_circle.rs
// and drawing_auto_mark.rs do.

///|
/// A centre mark, centre line or pitch circle that is drawn: its view and the box round it. A
/// view's automatic marks aren't among them.
pub struct ShownCentre {
  id : UInt64
  view : UInt64
  /// `mark`, `line` or `circle`.
  kind : String
  box : Aabb2
}

///|
/// The hole whose rim or centre was picked.
fn Picked::hole(self : Picked) -> ModelEdge raise DrawingError {
  match self.what {
    Round(edge, ..) => edge
    Point({ centre: true, edges: [name], body, feature, path, .. }) =>
      { body, feature, name, path, }
    _ => raise Invalid("pick the rim of a round hole, seen from the front")
  }
}

///|
/// The corner or the centre that was picked.
fn Picked::point(self : Picked) -> ModelPoint raise DrawingError {
  match self.what {
    Point(point) => point
    Round({ body, feature, name, path, }, ..) =>
      {
        body,
        feature,
        edges: [name],
        path,
        centre: true,
        end: None,
        found: None,
      }
    _ => raise Invalid("pick a corner or the centre of a hole")
  }
}

///|
/// A view on which marks are placed by picks, and the bodies there.
fn Drawing::marked_view(
  self : Drawing,
  view : UInt64,
  bodies : Bodies,
) -> MarkedView raise DrawingError {
  let resolved = self.resolve(view)
  let whole = self.source_bodies({ ..resolved, cut: None, }, () => Ok(bodies))
  {
    view: resolved,
    frame: whole.view_frame(resolved, vec2(0.0, 0.0)),
    bodies: whole,
    iso: true,
  }
}

///|
/// The drawing with one more record in the list `key`, once it is seen to be drawn.
fn Drawing::with_centre(
  self : Drawing,
  key : String,
  on : MarkedView,
  view : UInt64,
  fields : Array[(String, Json)],
  overshoot_mm : Double,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let id = self.new_id(ids)
  let record = Json::object(
    Map(
      [
        ("id", id_json(id)),
        ("view", id_json(view)),
        ..fields,
        ("overshoot_mm", number(overshoot_mm)),
      ],
    ),
  )
  ignore(on.centre(Centre::read(key, record)))
  let next = self.with_fields([
    (key, sorted_records([..self.stored(key), record])),
  ])
  (next, id)
}

///|
/// The drawing with what the picked holes make on `view`, and the new ids: one hole a centre mark,
/// two a mark on each and a line between them, three or more a circle through their centres.
/// `overshoot_mm` is how far the lines run past the holes on paper.
pub fn Drawing::add_centres(
  self : Drawing,
  view : UInt64,
  holes : Array[Picked],
  overshoot_mm : Double,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, Array[UInt64]) raise DrawingError {
  require(
    holes.length() >= 1 && holes.length() <= MAX_CIRCLE_HOLES,
    "pick 1 to 1024 holes",
  )
  let edges = []
  for hole in holes {
    edges.push(hole.hole())
  }
  require(!names_twice(edges), "it names a hole twice")
  let on = self.marked_view(view, bodies)
  if edges.length() >= MIN_CIRCLE_HOLES {
    let holes = Json::array(edges.map(edge => edge.to_json()))
    let (next, id) = self.with_centre(
      "centre_circles",
      on,
      view,
      [("holes", holes)],
      overshoot_mm,
      ids,
    )
    return (next, [id])
  }
  let made = []
  let mut next = self
  for edge in edges {
    let (with_mark, id) = next.with_centre(
      "centre_marks",
      on,
      view,
      [("edge", edge.to_json())],
      overshoot_mm,
      ids,
    )
    next = with_mark
    made.push(id)
  }
  if holes is [a, b] {
    let (a, b) = (a.point(), b.point())
    let (with_line, id) = next.with_centre(
      "centre_lines",
      on,
      view,
      [("a", a.to_json()), ("b", b.to_json())],
      overshoot_mm,
      ids,
    )
    next = with_line
    made.push(id)
  }
  (next, made)
}

///|
/// The drawing with a centre line on `view` from one picked corner or centre to another, and its
/// id.
pub fn Drawing::add_centre_line(
  self : Drawing,
  view : UInt64,
  from : Picked,
  to : Picked,
  overshoot_mm : Double,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let (a, b) = (from.point(), to.point())
  self.with_centre(
    "centre_lines",
    self.marked_view(view, bodies),
    view,
    [("a", a.to_json()), ("b", b.to_json())],
    overshoot_mm,
    ids,
  )
}

///|
/// The drawing with the overshoot of centre annotation `id` set: of all its ends, or of one end
/// alone, which is 0 to 3 for a mark's +x, +y, -x and -y and 0 or 1 for a line's ends.
pub fn Drawing::set_overshoot(
  self : Drawing,
  id : UInt64,
  overshoot_mm : Double,
  end? : Int32,
) -> Drawing raise DrawingError {
  for list in centre_lists {
    let key = list.0
    let items = self.stored(key)
    for i, item in items {
      guard stored_id(item) == Some(id) && item is Object(fields) else {
        continue
      }
      let fields = fields.copy()
      match end {
        None => {
          fields["overshoot_mm"] = number(overshoot_mm)
          fields.remove("end_overshoot_mm")
        }
        Some(end) => {
          let ends = match Centre::read(key, item).kind {
            Cross(_, over) => over
            Join(_, _, over) => [over.0, over.1]
            Pitch(_, _) =>
              raise Invalid("a centre circle's lines have one overshoot")
          }
          require(end >= 0 && end < ends.length(), "there is no such end")
          ends[end] = overshoot_mm
          // Even ends are saved as one.
          if ends.all(each => each == ends[0]) {
            fields["overshoot_mm"] = number(ends[0])
            fields.remove("end_overshoot_mm")
          } else {
            fields["end_overshoot_mm"] = Json::array(ends.map(number))
          }
        }
      }
      ignore(Centre::read(key, Json::object(fields)))
      items[i] = Json::object(fields)
      return self.with_fields([(key, Json::array(items))])
    }
  }
  raise Invalid("no centre mark or line \{encode_id(id)}")
}

///|
/// The drawing without centre annotation `id`.
pub fn Drawing::remove_centre(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  for list in centre_lists {
    let items = self.stored(list.0)
    let kept = items.filter(item => stored_id(item) != Some(id))
    if kept.length() < items.length() {
      return self.with_fields([(list.0, Json::array(kept))])
    }
  }
  raise Invalid("no centre mark or line \{encode_id(id)}")
}

///|
/// Whether `view` draws its centre marks by itself, and how many it leaves out.
pub fn Drawing::automatic_marks(
  self : Drawing,
  view : UInt64,
) -> Int32? raise DrawingError {
  guard self.view(view) is Some(on) else {
    raise Invalid("the drawing has no such view")
  }
  match on.auto_marks {
    Some(rule) => Some(read_exclusions(rule).length())
    None => None
  }
}

///|
/// The drawing with the automatic centre marks of `view` on or off: a mark on each round hole and
/// rim, a circle through evenly laid holes, and a line along each round feature seen from the side.
/// Off forgets which were left out.
pub fn Drawing::set_automatic_marks(
  self : Drawing,
  view : UInt64,
  on : Bool,
) -> Drawing raise DrawingError {
  if (self.automatic_marks(view) is Some(_)) == on {
    return self
  }
  self.with_fields([
    (
      "views",
      self.changed_view(view, fields => {
        if on {
          fields["centre_marks"] = Json::object(Map([]))
        } else {
          fields.remove("centre_marks")
        }
      }),
    ),
  ])
}

///|
/// The drawing with the automatic mark of the picked rim left out of `view`.
pub fn Drawing::leave_out_mark(
  self : Drawing,
  view : UInt64,
  pick : Picked,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  guard self.view(view) is Some(of) else {
    raise Invalid("the drawing has no such view")
  }
  guard of.auto_marks is Some(rule) else {
    raise Invalid("automatic centre marks are disabled on this view")
  }
  let edge = match pick.what {
    Straight(edge, _) => edge
    _ => pick.hole()
  }
  let key = edge.key()
  let (marks, lines) = self.marked_view(view, bodies).scan()
  let among = (sources : Array[ModelEdge]) => sources.any(e => e.key() == key)
  if !marks.any(mark => among(mark.sources)) &&
    !lines.any(line => among(line.sources)) {
    raise Invalid(
      "the edge is not part of an eligible automatic centre mark or line",
    )
  }
  let out = read_exclusions(rule)
  if among(out) {
    return self
  }
  self.with_exclusions(view, [..out, edge])
}

///|
/// The drawing with every mark back that was left out of the automatic ones of `view`.
pub fn Drawing::restore_marks(
  self : Drawing,
  view : UInt64,
) -> Drawing raise DrawingError {
  if self.automatic_marks(view) is Some(count) && count > 0 {
    self.with_exclusions(view, [])
  } else {
    self
  }
}

///|
fn Drawing::with_exclusions(
  self : Drawing,
  view : UInt64,
  edges : Array[ModelEdge],
) -> Drawing raise DrawingError {
  let rule : Map[String, Json] = Map([])
  if !edges.is_empty() {
    rule["exclude"] = Json::array(edges.map(edge => edge.to_json()))
  }
  self.with_fields([
    (
      "views",
      self.changed_view(view, fields => {
        fields["centre_marks"] = Json::object(rule)
      }),
    ),
  ])
}
