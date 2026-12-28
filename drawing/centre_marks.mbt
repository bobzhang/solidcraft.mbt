// Ported from crates/doc/src/drawing/centre_mark.rs, centre_line.rs and centre_circle.rs, and from
// crates/engine/src/drawing_scene_marks.rs: the centre marks, centre lines and pitch circles a
// drawing stores, found again on the bodies and drawn on their views.

///|
/// The fewest and the most holes a pitch circle goes through.
const MIN_CIRCLE_HOLES : Int32 = 3

///|
const MAX_CIRCLE_HOLES : Int32 = 1024

///|
/// The most of each kind in a drawing.
const MAX_CENTRES : Int32 = 10000

///|
priv enum CentreKind {
  /// On a circular edge, its arms' overshoots by +x, +y, -x and -y.
  Cross(ModelEdge, Array[Double])
  /// From point to point, and past each.
  Join(ModelPoint, ModelPoint, (Double, Double))
  /// Through the centres of holes, and past the rim of each.
  Pitch(Array[ModelEdge], Double)
}

///|
/// A centre mark, centre line or pitch circle as stored.
priv struct Centre {
  id : UInt64
  kind : CentreKind
}

///|
/// The lists of a stored drawing that hold them, and what one of each is called.
let centre_lists : ReadOnlyArray[(String, String)] = [
  ("centre_marks", "centre mark"),
  ("centre_lines", "centre line"),
  ("centre_circles", "centre circle"),
]

///|
fn read_overshoot(json : Json, whose : String) -> Double raise DrawingError {
  let over = as_number(json, "\{whose}'s overshoot")
  require(
    finite(over) && over >= 0.0 && over <= MAX_SIDE_MM,
    "\{whose}'s paper overshoot is 0 to 5000 mm",
  )
  over
}

///|
/// The overshoots of `count` ends: their own, or the shared one.
fn read_ends(
  fields : Map[String, Json],
  count : Int32,
  whose : String,
) -> Array[Double] raise DrawingError {
  let shared = read_overshoot(needed(fields, "overshoot_mm"), whose)
  match given(fields, "end_overshoot_mm") {
    None => Array::make(count, shared)
    Some(json) => {
      let ends = as_list(json, "\{whose}'s overshoots")
      require(
        ends.length() == count,
        "\{whose} has \{count} overshoots of its own",
      )
      ends.map(end => read_overshoot(end, whose))
    }
  }
}

///|
/// Record `json` of the list `key`.
fn Centre::read(key : String, json : Json) -> Centre raise DrawingError {
  match key {
    "centre_marks" => {
      let f = fields_of(json, "a centre mark", [
        "id", "view", "edge", "overshoot_mm", "end_overshoot_mm",
      ])
      {
        id: as_id(needed(f, "id")),
        kind: Cross(
          read_model_edge(needed(f, "edge")),
          read_ends(f, 4, "a centre mark"),
        ),
      }
    }
    "centre_lines" => {
      let f = fields_of(json, "a centre line", [
        "id", "view", "a", "b", "overshoot_mm", "end_overshoot_mm",
      ])
      let ends = read_ends(f, 2, "a centre line")
      {
        id: as_id(needed(f, "id")),
        kind: Join(
          read_model_point(needed(f, "a")),
          read_model_point(needed(f, "b")),
          (ends[0], ends[1]),
        ),
      }
    }
    _ => {
      let f = fields_of(json, "a centre circle", [
        "id", "view", "holes", "overshoot_mm",
      ])
      let holes = as_list(needed(f, "holes"), "a centre circle's holes").map(
        read_model_edge,
      )
      require(
        holes.length() >= MIN_CIRCLE_HOLES && holes.length() <= MAX_CIRCLE_HOLES,
        "a centre circle goes through 3 to 1024 holes",
      )
      require(!names_twice(holes), "it names a hole twice")
      {
        id: as_id(needed(f, "id")),
        kind: Pitch(
          holes,
          read_overshoot(needed(f, "overshoot_mm"), "a centre circle"),
        ),
      }
    }
  }
}

///|
/// What tells one named edge of a design from another.
fn ModelEdge::key(self : ModelEdge) -> String {
  "\{self.body}\n\{self.feature}\n\{self.path.map(id => id.to_string()).join(",")}\n\{self.name}"
}

///|
fn names_twice(edges : Array[ModelEdge]) -> Bool {
  Set::from_array(edges.map(e => e.key())).length() != edges.length()
}

///|
/// The centre annotations stored for the views of sheet `id`, by list; one that can't be read as
/// why. Of the records of a view that isn't there none is told.
fn Drawing::centres_on(
  self : Drawing,
  id : UInt64,
) -> Array[(UInt64, UInt64, String, Result[Centre, DrawingError])] {
  let out = []
  for list in centre_lists {
    let (key, name) = list
    for json in self.stored(key) {
      guard json is Object(fields) &&
        (Some(as_id(needed(fields, "view"))) catch { _ => None }) is Some(view) &&
        self.view(view) is Some(on) &&
        on.sheet == id else {
        continue
      }
      let read : Result[Centre, DrawingError] = Ok(Centre::read(key, json)) catch {
        e => Err(e)
      }
      out.push((view, stored_id(json).unwrap_or(0UL), name, read))
    }
  }
  out
}

///|
/// The rules of the stored lists that don't hang on a view.
fn Drawing::check_centres(self : Drawing) -> Unit raise DrawingError {
  for list in centre_lists {
    let items = self.stored(list.0)
    require(
      items.length() <= MAX_CENTRES,
      "a drawing has at most 10000 \{list.1}s",
    )
    for item in items {
      if item is Object(fields) {
        let view = as_id(needed(fields, "view"))
        require(
          self.view(view) is Some(_),
          "a \{list.1} is on view \{encode_id(view)}, which the drawing doesn't have",
        )
      }
    }
  }
}

///|
/// What `read` finds by its edges' names. Where a name tells its edge from others by a number the
/// kernel gives, it is taken only when all ways to give these numbers that can be read agree.
fn[T] Bodies::settled(
  self : Bodies,
  read : () -> T raise DrawingError,
  same : (T, T) -> Bool,
) -> T raise DrawingError {
  let unsure = NotYet("telling which of several edges with like names it is on")
  let (found, _) = self.readings(read, unsure)
  guard found is [first, .. rest] && rest.iter().all(one => same(first, one)) else {
    raise unsure
  }
  first
}

///|
fn near_points(p : Vec3, q : Vec3) -> Bool {
  p.dist(q) <= point_tolerance(p) * 10.0
}

///|
/// How far the middle of a circle is from the ellipse an open arc of it lies on in a view, along
/// the view's two axes; none for a whole circle and one seen edge-on.
fn projected_radii(
  axis : Vec3,
  angle : Double,
  radius : Double,
  basis : Plane,
) -> (Double, Double)? {
  if !(angle >= SAME_ANGLE && angle < TAU - SAME_ANGLE) ||
    !finite(radius) ||
    radius <= 0.0 {
    return None
  }
  guard @geom.direction_cosine(axis, basis.x.cross(basis.y)) is Some(depth) &&
    depth.abs() > SEEN_EDGE_ON &&
    @geom.direction_cosine(axis, basis.x) is Some(x) &&
    @geom.direction_cosine(axis, basis.y) is Some(y) else {
    return None
  }
  let depth = depth.abs()
  let along = (u : Double) => radius * (depth / @det.hypot(depth, u))
  Some((along(x), along(y)))
}

///|
/// The centre of a circular edge in the design and how far its rim is from it along the axes of
/// `basis`: a circle or an arc seen face-on, or an open arc seen at a slant.
fn Bodies::mark_circle(
  self : Bodies,
  edge : ModelEdge,
  basis : Plane,
) -> (Vec3, (Double, Double)) raise DrawingError {
  let face_on = try self.whole_arc(edge, basis) catch {
    Invalid(_) as why => Err(why)
    e => raise e
  } noraise {
    found => Ok(found)
  }
  match face_on {
    Ok((radius, points)) => (points[0], (radius, radius))
    Err(why) => {
      let found = self.edges(edge)
      if found.circle(1.0 - 5.0e-11) is Some(circles) {
        let c = circles[0]
        if projected_radii(
            found.part.place.vector(c.axis),
            c.angle,
            c.radius,
            basis,
          )
          is Some(radii) {
          return (found.part.place.point(c.center), radii)
        }
      }
      raise why
    }
  }
}

///|
/// The circle through all of `points` within `tol`: the one through three of them as far apart as
/// they go.
fn circle_through(
  points : Array[Vec2],
  tol : Double,
  name : (Int32) -> String,
) -> (Vec2, Double) raise DrawingError {
  let on_line : DrawingError = Invalid(
    "the hole centres lie on one line, not a circle",
  )
  // Of points as far, the last.
  let farthest = (key : (Vec2) -> Double) => {
    let mut at = 0
    let mut far = @double.neg_infinity
    for i, p in points {
      if key(p) >= far {
        at = i
        far = key(p)
      }
    }
    at
  }
  let a = points[0]
  let b = points[farthest(p => p.dist(a))]
  guard (b - a).normalized() is Some(along) else { raise on_line }
  let off = (p : Vec2) => cross2(along, p - a).abs()
  let c = points[farthest(off)]
  if off(c) <= tol {
    raise on_line
  }
  let (ab, ac) = (c - a, b - a)
  let (ab2, ac2) = (ab.x * ab.x + ab.y * ab.y, ac.x * ac.x + ac.y * ac.y)
  let d = 2.0 * (ab.x * ac.y - ab.y * ac.x)
  if !finite(d) || d.abs() < 1.0e-12 {
    raise on_line
  }
  let centre = vec2(
    a.x + (ac.y * ab2 - ab.y * ac2) / d,
    a.y + (ab.x * ac2 - ac.x * ab2) / d,
  )
  let radius = centre.dist(a)
  if !centre.is_finite() || !finite(radius) || radius <= 1.0e-9 {
    raise on_line
  }
  for i, p in points {
    let by = (p.dist(centre) - radius).abs()
    if !(by <= tol) {
      raise Invalid(
        "the hole centres don't lie on one circle: hole `\{name(i)}` is \{fixed(by, 3)} mm off it",
      )
    }
  }
  (centre, radius)
}

///|
/// The view a centre annotation is drawn on.
priv struct MarkedView {
  view : ResolvedView
  /// Its middle at the paper's origin.
  frame : ViewFrame
  /// The bodies as they are before a section's cut.
  bodies : Bodies
  iso : Bool
}

///|
/// The circle through the centres of the holes with these rims, seen from the front: its centre, its
/// radius, and each hole's.
fn Bodies::pitch(
  self : Bodies,
  edges : Array[ModelEdge],
  basis : Plane,
) -> (Vec3, Double, Array[(Vec3, Double)]) raise DrawingError {
  let holes = self.settled(
    () => {
      let out = []
      for edge in edges {
        let (radius, points) = self.whole_arc(edge, basis)
        out.push((points[0], radius))
      }
      out
    },
    (a, b) => {
      Array::makei(a.length(), i => i).all(i => {
        near_points(a[i].0, b[i].0) &&
        (a[i].1 - b[i].1).abs() <= 1.0e-6 * fmax(1.0, a[i].1)
      })
    },
  )
  let mut tol = 0.0
  for edge in edges {
    tol = fmax(tol, self.edges(edge).tolerance())
  }
  let (at, radius) = circle_through(
    holes.map(hole => to_local(basis, hole.0)),
    tol,
    i => edges[i].name,
  )
  (basis.origin + basis.x.scale(at.x) + basis.y.scale(at.y), radius, holes)
}

///|
/// The lines of a stored centre annotation, round its view's middle.
fn MarkedView::centre(
  self : MarkedView,
  centre : Centre,
) -> Array[Item] raise DrawingError {
  let { view, frame, bodies, iso, } = self
  let group = view.line_group
  let scale = view.scale.factor()
  match centre.kind {
    Cross(edge, over) => {
      let (at, (rx, ry)) = bodies.settled(
        () => bodies.mark_circle(edge, view.drawn()),
        (a, b) => {
          near_points(a.0, b.0) &&
          (a.1.0 - b.1.0).abs() <= 1.0e-6 * fmax(1.0, a.1.0) &&
          (a.1.1 - b.1.1).abs() <= 1.0e-6 * fmax(1.0, a.1.1)
        },
      )
      centre_cross(frame.to_paper(at), (rx * scale, ry * scale), over).map(seg => {
        centre_stroke(seg, group, iso)
      })
    }
    Join(a, b, over) => {
      let (p, q) = bodies.settled(() => (bodies.point(a), bodies.point(b)), (
        a,
        b,
      ) => near_points(a.0, b.0) && near_points(a.1, b.1))
      if !(to_local(view.basis, p).dist(to_local(view.basis, q)) > GAP_EPS) {
        raise Invalid("the centre-line endpoints coincide in the view")
      }
      [
        centre_stroke(
          centre_line(frame.to_paper(p), frame.to_paper(q), over),
          group,
          iso,
        ),
      ]
    }
    Pitch(edges, over) => {
      let (at, radius, holes) = bodies.pitch(edges, view.basis)
      let (halves, lines) = pitch_circle(
        frame.to_paper(at),
        radius * scale,
        holes.map(hole => (frame.to_paper(hole.0), hole.1 * scale)),
        over,
      )
      let items = halves.map(half => centre_stroke(half, group, iso))
      items.append(lines.map(line => centre_stroke(line, group, iso)))
      items
    }
  }
}

///|
/// The part of a mark a detail view's window shows.
fn MarkedView::shown(
  self : MarkedView,
  items : Array[Item],
) -> Array[Item] raise DrawingError {
  match self.view.detail {
    Some((region, _)) => region.mapped(self.frame.map).cut(items)
    None => items
  }
}

///|
/// The straight strokes of marks, which the extension lines of dimensions from their centres start
/// past.
fn straight_strokes(groups : Array[Group]) -> Array[(Vec2, Vec2)] {
  let out = []
  for group in groups {
    for item in group.items {
      if item is Stroke(path~, ..) {
        for seg in path {
          if seg is Line(a~, b~) {
            out.push((a, b))
          }
        }
      }
    }
  }
  out
}

///|
/// View `view` as what stands on it is found and drawn; none when it isn't drawn.
fn Drawing::view_marked(
  self : Drawing,
  sheet : Sheet,
  view : UInt64,
  on_views : Map[UInt64, (ResolvedView, ViewPicture)],
  bodies : () -> Result[Bodies, DrawingError],
) -> MarkedView? raise DrawingError {
  guard on_views.get(view) is Some((resolved, _)) else { return None }
  let whole = self.source_bodies({ ..resolved, cut: None, }, bodies)
  let frame = self
    .source_bodies(resolved, bodies)
    .view_frame(resolved, vec2(0.0, 0.0))
  Some({ view: resolved, frame, bodies: whole, iso: sheet.paper.is_iso_a(), })
}

///|
/// The centre marks and centre lines of a sheet's drawn views, the marks first, each with its view
/// and round that view's middle. Why one isn't drawn goes to `gaps`.
fn Drawing::centre_groups(
  self : Drawing,
  sheet : Sheet,
  on_views : Map[UInt64, (ResolvedView, ViewPicture)],
  bodies : () -> Result[Bodies, DrawingError],
  gaps : Omitted,
) -> Array[(UInt64, Group)] {
  let marked = (view : UInt64) => {
    guard self.view_marked(sheet, view, on_views, bodies) is Some(on) else {
      raise Invalid("its view isn't drawn")
    }
    on
  }
  let out : Array[(UInt64, Group)] = []
  for one in self.centres_on(sheet.id) {
    let (view, own, name, read) = one
    // One on a view that isn't drawn goes with it.
    if !on_views.contains(view) {
      continue
    }
    try {
      let centre = read.unwrap_or_error()
      let on = marked(view)
      let kind : ObjectKind = if centre.kind is Cross(_, _) {
        CentreMark
      } else {
        CentreLine
      }
      let items = on.shown(on.centre(centre))
      out.push((view, { object: centre.id, kind, items, }))
    } catch {
      e =>
        gaps.add(
          e,
          "a \{name}",
          if name == "centre mark" {
            CentreMark
          } else {
            CentreLine
          },
          own,
        )
    } noraise {
      _ => ()
    }
  }
  for view in self.views {
    guard view.auto_marks is Some(rule) && on_views.contains(view.id) else {
      continue
    }
    try {
      let on = marked(view.id)
      on.automatic(rule).map(items => on.shown(items))
    } catch {
      e => gaps.add(e, "the automatic centre marks of a view", View, view.id)
    } noraise {
      groups =>
        for items in groups {
          out.push((view.id, { object: view.id, kind: CentreMark, items, }))
        }
    }
  }
  let order = Array::makei(out.length(), i => i)
  let rank = (i : Int32) => {
    (if out[i].1.kind is CentreLine { 1 } else { 0 }, out[i].1.object, i)
  }
  order.sort_by((i, j) => rank(i).compare(rank(j)))
  order.map(i => out[i]).filter(one => !one.1.items.is_empty())
}
