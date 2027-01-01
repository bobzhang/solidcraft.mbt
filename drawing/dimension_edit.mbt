// Picking edges, corners and centres on a view, and the dimensions made of them. What is saved is
// as crates/engine/src/cmd/drawing_dimension.rs saves it: edges by name, never the point picked.

///|
/// How near to a line or a corner on paper a pick must be, in millimetres.
const PICK_MM : Double = 1.5

///|
/// How many steps a curve is looked at in.
const PICK_STEPS : Int32 = 24

///|
/// The most edges that name a corner.
const MAX_CORNER_EDGES : Int32 = 16

///|
/// What was picked on a view.
pub struct Picked {
  priv what : PickedPart
  /// Where it is on the sheet: a corner's one point, or an edge's line.
  line : Array[Vec2]
  /// `corner`, `centre`, `edge`, `circle`, `curve` or `outline`, `bend` on a flat pattern view, and
  /// `face` for one that `faces_for` lists.
  kind : String
}

///|
priv enum PickedPart {
  /// A corner or a centre.
  Point(ModelPoint)
  /// A straight edge, or a round one seen edge-on, with the points its two ends are at when
  /// they are corners.
  Straight(ModelEdge, Array[(ModelPoint, Vec2)])
  /// A circle or an arc seen face-on, and whether it runs half round or more.
  Round(ModelEdge, wide~ : Bool)
  /// Another curve.
  Curved(ModelEdge)
  /// The outline of a cylinder seen from the side.
  Side(OutlinePick)
  /// A face chosen from a list.
  ByFace(ModelEdge)
  /// A place of a body's flat pattern.
  OnFlat(String, FlatRef)
}

///|
/// The corners of a body's edges: each point with the edges that end there.
fn corners_of(named : @build.NamedEdges) -> Array[(Vec3, Array[Int32])] {
  let out : Array[(Vec3, Array[Int32])] = []
  for i in 0..<named.count() {
    guard named.ends(i) is Some((a, b)) else { continue }
    for p in [a, b] {
      match out.iter().find_first(c => c.0.dist(p) <= point_tolerance(p)) {
        Some((_, edges)) => if !edges.contains(i) { edges.push(i) }
        None => out.push((p, [i]))
      }
    }
  }
  out
}

///|
fn ModelPoint::to_json(self : ModelPoint) -> Json {
  match self.found {
    Some(Sharp(a, b)) =>
      return { "intersection": { "a": a.to_json(), "b": b.to_json() } }
    Some(Crossing(edge, near)) =>
      return {
        "crossing": { "edge": edge.to_json(), "near": three_json(near) },
      }
    _ => ()
  }
  let fields = body_fields(self.body, self.feature)
  fields["edges"] = Json::array(self.edges.map(e => Json::string(e)))
  if self.centre {
    fields["centre"] = true
  }
  match self.end {
    Some(Midpoint) => fields["end_of_first"] = "midpoint"
    Some(Alone) => fields["end_of_first"] = "alone"
    _ => ()
  }
  if self.found is Some(Extreme(high~, along)) {
    fields["extreme"] = if high { "high" } else { "low" }
    if along is Some(along) {
      fields["extreme_along"] = three_json(along)
    }
  }
  with_path(fields, self.path)
}

///|
fn three_json(p : Vec3) -> Json {
  [number(p.x), number(p.y), number(p.z)]
}

///|
fn ModelLine::to_json(self : ModelLine) -> Json {
  match self {
    Edge(edge) => { "edge": edge.to_json() }
    Axis(face) => { "axis": face.to_json() }
  }
}

///|
/// As an angle keeps it: an edge as it is.
fn ModelLine::arm_json(self : ModelLine) -> Json {
  if self is Edge(edge) {
    edge.to_json()
  } else {
    self.to_json()
  }
}

///|
fn ModelEdge::to_json(self : ModelEdge) -> Json {
  let fields = body_fields(self.body, self.feature)
  fields["name"] = Json::string(self.name)
  with_path(fields, self.path)
}

///|
fn body_fields(body : String, feature : UInt64) -> Map[String, Json] {
  Map([
    ("body", Json::string(body)),
    ("origin_feature", number(feature.to_double())),
  ])
}

///|
fn with_path(fields : Map[String, Json], path : Array[UInt64]) -> Json {
  if !path.is_empty() {
    fields["path"] = Json::array(path.map(id => number(id.to_double())))
  }
  Json::object(fields)
}

///|
fn Way::to_json(self : Way) -> Json {
  match self {
    Horizontal => "horizontal"
    Vertical => "vertical"
    Aligned => "aligned"
    Along(v) => { "along": [number(v.x), number(v.y)] }
  }
}

///|
/// What is picked at `at` on the sheet: the corner or centre there before the line there, and of
/// several the one nearest to the eye. None where the view draws nothing.
pub fn Drawing::pick(
  self : Drawing,
  view : UInt64,
  at : Vec2,
  bodies : Bodies,
) -> Picked? raise DrawingError {
  let resolved = self.resolve(view)
  let bodies = self.source_bodies(resolved, () => Ok(bodies))
  // What a section view cuts away can't be picked.
  let kept = (p : Vec3) => {
    match resolved.cut {
      Some(cut) => cut.keeps(p) catch { _ => false }
      None => true
    }
  }
  let centre = self.view_centre(view)
  let frame = bodies.view_frame(resolved, centre)
  let eye = resolved.basis.x.cross(resolved.basis.y)
  let (tol, near) = (PICK_MM, at - centre)
  if resolved.flat is Some(of) {
    return bodies.pick_flat(of.body, frame, at)
  }
  // A hidden line that isn't drawn can't be picked, nor a corner of such lines alone.
  let drawn = bodies.picture(resolved).items
  if !drawn
    .iter()
    .any(item => {
      item is Stroke(path~, ..) &&
      path.iter().any(seg => distance_to_line(near, seg.polyline(0.05)) <= tol)
    }) {
    return None
  }
  // On a broken view what is picked is where it is in the unbroken picture.
  let at = match resolved.broken(frame) {
    Some(broken) => {
      guard broken.unbroken(at) is Some(at) else { return None }
      at
    }
    None => at
  }
  let mut best : (Double, Picked)? = None
  // Within a twentieth of a millimetre the one nearer to the eye wins.
  let offer = (
    distance : Double,
    depth : Double,
    rank : Double,
    made : () -> Picked?,
  ) => {
    if distance > tol {
      return
    }
    let score = rank * 1.0e12 + (distance / 0.05).floor() * 1.0e8 - depth
    if !(best is Some((least, _)) && score >= least) && made() is Some(picked) {
      best = Some((score, picked))
    }
  }
  for part in bodies.parts {
    let named = bodies.named(part) catch { _ => continue }
    let place = (p : Vec3) => part.place.point(p)
    let corners = corners_of(named)
    let unseen = match part.own.shape.brep {
      Some(brep) => within_barrels(brep)
      None => Set([])
    }
    let point_of = (edges : Array[Int32]) => {
      (
        {
          body: part.name,
          feature: part.feature,
          edges: edges.map(i => named.name(i)),
          path: part.path,
          centre: false,
          end: None,
          found: None,
        } : ModelPoint)
    }
    let edge_of = (i : Int32) => {
      (
        {
          body: part.name,
          feature: part.feature,
          name: named.name(i),
          path: part.path,
        } : ModelEdge)
    }
    for corner in corners {
      let (p, edges) = corner
      let here = frame.to_paper(place(p))
      if kept(place(p)) &&
        edges.length() >= 2 &&
        edges.length() <= MAX_CORNER_EDGES {
        offer(here.dist(at), place(p).dot(eye), 0.0, () => {
          Some({ what: Point(point_of(edges)), line: [here], kind: "corner", })
        })
      }
    }
    for i in 0..<named.count() {
      let points = named.points(i, PICK_STEPS).map(place)
      guard points is [first, .., last] else { continue }
      let line = points.map(p => frame.to_paper(p))
      let flat = points.all(p => {
        (p - first).dot(eye).abs() <= fmax(named.size() * 1.0e-7, 1.0e-9)
      })
      let round = if flat && !named.is_line(i) { named.round(i) } else { None }
      if round is Some(circle) && points.any(kept) {
        let middle = frame.to_paper(place(circle.center))
        offer(middle.dist(at), place(circle.center).dot(eye), 0.0, () => {
          Some({
            what: Point({ ..point_of([i]), centre: true, }),
            line: [middle],
            kind: "centre",
          })
        })
      }
      // A line seen end-on is a point.
      if line.all(p => p.dist(line[0]) <= SAME_POINT_MM) {
        continue
      }
      if !kept(nearest_point(at, line, points)) {
        continue
      }
      let depth = nearest_depth(at, line, points.map(p => p.dot(eye)))
      let rank = if unseen.contains(i) { 3.0 } else { 1.0 }
      offer(distance_to_line(at, line), depth, rank, () => {
        let edge = edge_of(i)
        match round {
          Some(circle) =>
            Some({
              what: Round(edge, wide=circle.angle >= PI - 1.0e-9),
              line,
              kind: "circle",
            })
          None =>
            if straight_on_paper(line) is Some((from, to)) &&
              (named.is_line(i) || named.round(i) is Some(_)) {
              let ends = []
              for p in [first, last] {
                if corners
                  .iter()
                  .find_first(c => place(c.0).dist(p) <= point_tolerance(p))
                  is Some((_, edges)) &&
                  edges.length() >= 2 &&
                  edges.length() <= MAX_CORNER_EDGES {
                  ends.push((point_of(edges), frame.to_paper(p)))
                }
              }
              Some({
                what: Straight(edge, ends),
                line: [from, to],
                kind: "edge",
              })
            } else {
              Some({ what: Curved(edge), line, kind: "curve", })
            }
        }
      })
    }
  }
  // An edge near the outline is meant before it.
  for part in bodies.parts {
    for outline in bodies.outlines(part, resolved.basis) {
      let (pick, (from, to), seen) = outline
      let line = [frame.to_paper(from), frame.to_paper(to)]
      if line[0].dist(line[1]) <= SAME_POINT_MM ||
        !kept(nearest_point(at, line, [from, to])) {
        continue
      }
      let depth = nearest_depth(at, line, [from.dot(eye), to.dot(eye)])
      offer(distance_to_line(at, line), depth, 2.0, () => {
        if seen() {
          Some({ what: Side(pick), line, kind: "outline", })
        } else {
          None
        }
      })
    }
  }
  best.map(found => found.1)
}

///|
fn distance_to_line(p : Vec2, line : Array[Vec2]) -> Double {
  let mut least = @double.infinity
  for i in 1..<line.length() {
    let (a, b) = (line[i - 1], line[i])
    let ab = b - a
    let len2 = ab.dot(ab)
    let t = if len2 > 0.0 {
      fmax(0.0, fmin(1.0, (p - a).dot(ab) / len2))
    } else {
      0.0
    }
    least = fmin(least, p.dist(a + ab.scale(t)))
  }
  least
}

///|
/// How near to the eye the line is where it passes `p`.
fn nearest_depth(
  p : Vec2,
  line : Array[Vec2],
  depths : Array[Double],
) -> Double {
  let mut least = @double.infinity
  let mut depth = 0.0
  for i in 1..<line.length() {
    let far = distance_to_line(p, [line[i - 1], line[i]])
    let here = fmax(depths[i - 1], depths[i])
    if far < least {
      least = far
      depth = here
    }
  }
  depth
}

///|
/// The point of the model whose image on `line` is nearest to `p`.
fn nearest_point(p : Vec2, line : Array[Vec2], points : Array[Vec3]) -> Vec3 {
  let mut least = @double.infinity
  let mut found = points[0]
  for i in 1..<line.length() {
    let (a, d) = (line[i - 1], line[i] - line[i - 1])
    let size = d.dot(d)
    let t = if size > 0.0 {
      fmin(fmax((p - a).dot(d) / size, 0.0), 1.0)
    } else {
      0.0
    }
    let far = p.dist(a + d.scale(t))
    if far < least {
      least = far
      found = points[i - 1] + (points[i] - points[i - 1]).scale(t)
    }
  }
  found
}

///|
/// The two ends of a line that is straight on paper.
fn straight_on_paper(line : Array[Vec2]) -> (Vec2, Vec2)? {
  let farthest = (from : Vec2) => {
    line
    .iter()
    .fold(init=from, (far, p) => {
      if p.dist(from) > far.dist(from) {
        p
      } else {
        far
      }
    })
  }
  let a = farthest(line[0])
  let b = farthest(a)
  if line.all(p => {
      distance_to_line(p, [a, b]) <= SAME_POINT_MM * (1.0 + a.dist(b))
    }) {
    Some((a, b))
  } else {
    None
  }
}

///|
/// What a dimension of `picks` measures, or what else to pick.
fn measures_of(picks : Array[Picked], way : Way) -> Measures raise DrawingError {
  let length_between = (a : Vec2, b : Vec2) => {
    // Across two parallel lines: square to them on the view.
    match (b - a).normalized() {
      Some(u) =>
        if u.x.abs() <= SAME_ANGLE {
          Horizontal
        } else if u.y.abs() <= SAME_ANGLE {
          Vertical
        } else {
          Along(u.perp())
        }
      None => Aligned
    }
  }
  let flat = picks.filter_map(p => {
    if p.what is OnFlat(body, place) {
      Some((body, place))
    } else {
      None
    }
  })
  if !flat.is_empty() {
    require(
      flat.length() == picks.length(),
      "a place on a flat pattern view goes with another on the same view",
    )
    return flat_measures(flat, way)
  }
  match picks.map(p => (p.what, p.line)) {
    [] => raise Invalid("pick an edge, or two corners")
    [(Straight(edge, _), _)] => Length(edge, way, as_model=false)
    [(Round(edge, wide~), _)] => Radial(edge, diameter=wide)
    [(Point(_), _)] => raise Invalid("pick what the distance goes to as well")
    [(ByFace(_), _), ..] | [_, (ByFace(_), _), ..] =>
      raise Invalid("a new dimension is of edges, outlines and corners")
    [(Side(one), _)] => one.measures(None, way)
    [(Side(one), _), (Side(other), _)] => one.measures(Some(other), way)
    [(Side(_), _), _] | [_, (Side(_), _)] =>
      raise Invalid(
        "a distance to the outline of a round face goes to another such outline: pick that, or an edge or a corner instead of the outline",
      )
    [(Curved(_), _), ..] | [_, (Curved(_), _), ..] =>
      raise Invalid(
        "that edge is neither straight nor a circle in this view: pick its corners",
      )
    [(Straight(a, ends_a), line_a), (Straight(b, ends_b), line_b)] => {
      guard (line_a[line_a.length() - 1] - line_a[0]).normalized() is Some(u) &&
        (line_b[line_b.length() - 1] - line_b[0]).normalized() is Some(v) else {
        raise Invalid("an edge has no length in this view")
      }
      if u.perp().dot(v).abs() > 1.0e-6 {
        return Angle(Edge(a), Edge(b), as_model=false, other_side=false)
      }
      guard ends_a is [(p, _), ..] && ends_b is [(q, _), ..] else {
        raise Invalid("those edges end at no corner: pick corners")
      }
      Linear(
        p,
        q,
        length_between(line_a[0], line_a[line_a.length() - 1]),
        as_model=false,
      )
    }
    [first, second] => {
      let mut across : Way? = None
      let point = (one : (PickedPart, Array[Vec2])) => {
        match one {
          (Point(p), _) => p
          (Round(edge, ..), _) =>
            (
              {
                body: edge.body,
                feature: edge.feature,
                edges: [edge.name],
                path: edge.path,
                centre: true,
                end: None,
                found: None,
              } : ModelPoint)
          (Straight(_, ends), line) => {
            across = Some(length_between(line[0], line[line.length() - 1]))
            guard ends is [(p, _), ..] else {
              raise Invalid("that edge ends at no corner: pick a corner")
            }
            p
          }
          _ => raise Invalid("pick corners")
        }
      }
      let (a, b) = (point(first), point(second))
      Linear(a, b, across.unwrap_or(way), as_model=false)
    }
    _ => raise Invalid("a dimension is of one or two things")
  }
}

///|
/// The point a corner, a centre or a circle picked on a view stands for.
fn Picked::corner(self : Picked) -> ModelPoint raise DrawingError {
  match self.what {
    Point(p) => p
    Round(edge, ..) =>
      {
        body: edge.body,
        feature: edge.feature,
        edges: [edge.name],
        path: edge.path,
        centre: true,
        end: None,
        found: None,
      }
    OnFlat(_, _) => raise Invalid(NO_MODEL_EDGES)
    _ => raise Invalid("a chain or a set goes through corners and centres")
  }
}

///|
/// The most points of a chain and targets of a set.
const MAX_SET : Int32 = 64

///|
/// What a `chain`, a `baseline` or an `ordinate` set through `picks` measures; the last two go
/// from the first pick to each of the others.
fn set_of(
  kind : String,
  picks : Array[Picked],
  way : Way,
) -> Measures raise DrawingError {
  let points = picks.map(p => p.corner())
  let most = if kind == "chain" { MAX_SET } else { MAX_SET + 1 }
  require(points.length() <= most, "a set has at most \{most} points")
  let least = if kind == "ordinate" { 2 } else { 3 }
  require(points.length() >= least, "pick at least \{least} points")
  match kind {
    "chain" => Chain(points, way)
    "baseline" => Baseline(points[0], points[1:].to_owned(), way)
    "ordinate" => Ordinate(points[0], points[1:].to_owned(), way)
    other => raise Invalid("there is no set of dimensions `\{other}`")
  }
}

///|
fn Measures::to_json(self : Measures) -> Json {
  let reading = (as_model : Bool) => {
    Json::string(if as_model { "true" } else { "projected" })
  }
  match self {
    Linear(a, b, way, as_model~) =>
      {
        "linear": {
          "a": a.to_json(),
          "b": b.to_json(),
          "direction": way.to_json(),
          "reading": reading(as_model),
        },
      }
    Length(edge, way, as_model~) =>
      {
        "length": {
          "edge": edge.to_json(),
          "direction": way.to_json(),
          "reading": reading(as_model),
        },
      }
    Angle(a, b, as_model~, other_side~) => {
      let fields : Map[String, Json] = Map([
        ("a", a.arm_json()),
        ("b", b.arm_json()),
        ("reading", reading(as_model)),
      ])
      if other_side {
        fields["other_side"] = true
      }
      { "angle": Json::object(fields) }
    }
    Radial(edge, diameter~) => {
      let fields : Map[String, Json] = Map([("edge", edge.to_json())])
      if diameter {
        fields["diameter"] = true
      }
      { "radial": Json::object(fields) }
    }
    Chain(points, way) =>
      {
        "chain": {
          "points": Json::array(points.map(p => p.to_json())),
          "direction": way.to_json(),
        },
      }
    Baseline(origin, targets, way) =>
      {
        "baseline": {
          "origin": origin.to_json(),
          "targets": Json::array(targets.map(p => p.to_json())),
          "direction": way.to_json(),
        },
      }
    Cylinder(face) => { "cylinder": { "face": face.to_json() } }
    Outlines(a, b, way) => {
      let side = (one : Outline) => {
        Json::object(
          Map([
            ("face", one.face.to_json()),
            ("side", Json::string(if one.far { "far" } else { "near" })),
          ]),
        )
      }
      {
        "silhouettes": {
          "a": side(a),
          "b": side(b),
          "direction": way.to_json(),
        },
      }
    }
    Faces(a, b, way) =>
      {
        "faces": {
          "a": a.to_json(),
          "b": b.to_json(),
          "direction": way.to_json(),
        },
      }
    FlatDistance(body, a, b, way) =>
      {
        "flat_distance": {
          "body": body,
          "a": a.to_json(),
          "b": b.to_json(),
          "direction": way.to_json(),
        },
      }
    FlatLength(body, line, way) =>
      {
        "flat_length": {
          "body": body,
          "line": line.to_json(),
          "direction": way.to_json(),
        },
      }
    FlatRadial(body, hole, diameter~) => {
      let fields : Map[String, Json] = { "body": body, "hole": hole.to_json() }
      if diameter {
        fields["diameter"] = true
      }
      { "flat_radial": Json::object(fields) }
    }
    Sphere(face) => { "sphere": { "face": face.to_json() } }
    Cone(face) => { "cone": { "face": face.to_json() } }
    Torus(face) => { "torus": { "face": face.to_json() } }
    Ordinate(origin, targets, way) =>
      {
        "ordinate": {
          "origin": origin.to_json(),
          "targets": Json::array(targets.map(p => p.to_json())),
          "direction": way.to_json(),
        },
      }
  }
}

///|
/// The offset and the text's place of a line between two points through `at`.
fn placed_beside(
  a : Vec2,
  b : Vec2,
  coords : LineCoords,
  at : Vec2,
) -> (Double, Vec2?) {
  let middle = (a + b).scale(0.5)
  let beside = coords.along(at - middle)
  // Near the middle the text stays there.
  let half = coords.along(b - a).abs() * 0.5
  (
    coords.across(at - middle),
    if beside.abs() <= fmax(half * 0.5, 2.0) {
      None
    } else {
      Some(at)
    },
  )
}

///|
/// The same between two outlines, whose ends it runs from go by its side.
fn placed_across(on : Array[Vec2], way : Way, at : Vec2) -> (Double, Vec2?) {
  for side in [1.0, -1.0] {
    guard across_ends(on, way, side) is Some((a, b, coords)) else { continue }
    let placed = placed_beside(a, b, coords, at)
    if (placed.0 >= 0.0) == (side > 0.0) {
      return placed
    }
  }
  (10.0, None)
}

///|
/// Where a dimension's line and text are when a person puts them at `at`, from the view's centre
/// before its turn: its offset, and its text's place unless that is the middle of the line.
fn Measures::placed(
  self : Measures,
  on : Array[Vec2],
  at : Vec2,
) -> (Double, Vec2?) {
  match (self, on) {
    (
      Linear(_, _, way, ..)
      | Length(_, way, ..)
      | FlatDistance(_, _, _, way)
      | FlatLength(_, _, way),
      [a, b],
    ) => {
      guard LineCoords::forward(way, b - a) is Some(coords) else {
        return (10.0, None)
      }
      placed_beside(a, b, coords, at)
    }
    (Cylinder(_), [_, _, _, _]) => placed_across(on, Aligned, at)
    (Outlines(_, _, way) | Faces(_, _, way), [_, _, _, _]) =>
      placed_across(on, way, at)
    (Angle(_, _, ..) | Cone(_), [a0, a1, b0, b1]) =>
      match crossing_of(a0, a1, b0, b1) {
        Some(vertex) => (at.dist(vertex), Some(at))
        None => (10.0, None)
      }
    (
      Radial(_, ..)
      | FlatRadial(_, _, ..)
      | Sphere(_)
      | Torus(_),
      [centre, start, ..],
    ) => (at.dist(centre) - centre.dist(start), Some(at))
    _ => (10.0, None)
  }
}

///|
/// How a new dimension is told to be: which way it measures, and where its line goes on the sheet.
pub(all) struct NewDimension {
  /// `aligned`, `horizontal` or `vertical`.
  direction : String
  at : Vec2?
  /// Of a circle: its diameter or its radius, or as it comes.
  diameter : Bool?
  /// Of two lines: the other angle between them.
  other_side : Bool
  decimals : Int32
}

///|
pub fn NewDimension::usual() -> NewDimension {
  {
    direction: "aligned",
    at: None,
    diameter: None,
    other_side: false,
    decimals: 2,
  }
}

///|
/// The drawing with a dimension of what was picked on `view`, and its id. What the view can't
/// measure is refused as when it is drawn.
pub fn Drawing::add_dimension(
  self : Drawing,
  view : UInt64,
  picks : Array[Picked],
  how : NewDimension,
  bodies : Bodies,
  ids : IdSource,
  lettering? : Lettering,
) -> (Drawing, UInt64) raise DrawingError {
  let way = how.way()
  let kind = match measures_of(picks, way) {
    Radial(edge, diameter~) =>
      Measures::Radial(edge, diameter=how.diameter.unwrap_or(diameter))
    FlatRadial(body, hole, diameter~) =>
      FlatRadial(body, hole, diameter=how.diameter.unwrap_or(diameter))
    Angle(a, b, as_model~, ..) =>
      Angle(a, b, as_model~, other_side=how.other_side)
    other => other
  }
  self.add_measures(view, kind, how, bodies, ids, lettering?)
}

///|
/// The drawing with a `chain`, a `baseline` or an `ordinate` set through the corners and centres
/// picked on `view`, and its id; the last two are measured from the first pick.
pub fn Drawing::add_dimension_set(
  self : Drawing,
  view : UInt64,
  kind : String,
  picks : Array[Picked],
  how : NewDimension,
  bodies : Bodies,
  ids : IdSource,
  lettering? : Lettering,
) -> (Drawing, UInt64) raise DrawingError {
  self.add_measures(
    view,
    set_of(kind, picks, how.way()),
    how,
    bodies,
    ids,
    lettering?,
  )
}

///|
fn NewDimension::way(self : NewDimension) -> Way raise DrawingError {
  match self.direction {
    "horizontal" => Horizontal
    "vertical" => Vertical
    "aligned" => Aligned
    other => raise Invalid("there is no direction `\{other}`")
  }
}

///|
fn Drawing::add_measures(
  self : Drawing,
  view : UInt64,
  kind : Measures,
  how : NewDimension,
  bodies : Bodies,
  ids : IdSource,
  lettering? : Lettering,
  clear_ends~ : Bool = true,
  overall~ : Bool = false,
) -> (Drawing, UInt64) raise DrawingError {
  require(
    how.decimals >= 0 && how.decimals <= 6,
    "a dimension shows at most 6 decimals",
  )
  let id = self.new_id(ids)
  let record : Map[String, Json] = Map([
    ("id", id_json(id)),
    ("view", id_json(view)),
    ("kind", kind.to_json()),
    ("offset_mm", 10),
    ("text", "centred"),
    ("decimals", number(how.decimals.to_double())),
  ])
  let resolved = self.resolve(view)
  let bodies = self.source_bodies(resolved, () => Ok(bodies))
  let found = bodies.measured_as_named(
    Dimension::read(Json::object(record)),
    resolved,
  )
  record["last_good"] = number(found.value)
  bodies.check_anchors(id, kind, found, resolved)
  if how.at is Some(at) {
    self.put_line(record, kind, found, resolved, bodies, at)
  } else {
    record["offset_mm"] = number(
      self.default_offset(
        record,
        kind,
        found,
        resolved,
        bodies,
        lettering?,
        clear_ends~,
        overall~,
      ),
    )
  }
  // Read again as it will be: edges of like names must be told apart by the value just saved.
  ignore(bodies.measured(Dimension::read(Json::object(record)), resolved))
  let next = self.with_fields([
    (
      "dimensions",
      sorted_records([..self.stored("dimensions"), Json::object(record)]),
    ),
  ])
  (next, id)
}

///|
/// The offset of a chain or a set whose line, nearest line or leaders' ends are to pass through
/// `at`; `corners` are of the box round what the view draws. None for another kind.
fn Measures::placed_set(
  self : Measures,
  on : Array[Vec2],
  at : Vec2,
  corners : () -> Array[Vec2] raise DrawingError,
) -> Double? raise DrawingError {
  let (way, reach, least) = match self {
    Chain(_, way) => (way, on, 0.0)
    Baseline(_, _, way) => (way, on, 0.0)
    Ordinate(_, _, way) => (way, [..on, ..corners()], SHORTEST_SET_MM)
    _ => return None
  }
  guard on is [first, .., last] &&
    LineCoords::forward(way, last - first) is Some(coords) else {
    raise Invalid("a set has no place on the view")
  }
  if self is Chain(_, _) {
    return Some(coords.across(at - (first + last).scale(0.5)))
  }
  for side in [1.0, -1.0] {
    let offset = coords.across(at) - coords.reach(reach, side)
    if (offset < 0.0) == (side < 0.0) {
      return Some(if offset.abs() < least { side * least } else { offset })
    }
  }
  raise Invalid(
    "a set's lines stand outside what it measures: put it past its outermost point on one side",
  )
}

///|
fn Drawing::put_line(
  self : Drawing,
  record : Map[String, Json],
  kind : Measures,
  found : Measured,
  view : ResolvedView,
  bodies : Bodies,
  at : Vec2,
) -> Unit raise DrawingError {
  let (sin, cos) = turn_sin_cos(view.rotation)
  let turn : Turn = { sin, cos, }
  let frame = bodies.view_frame(view, vec2(0.0, 0.0))
  guard view.anchors(frame, found) is Some(on) else {
    raise Invalid("a dimension has an anchor inside a removed break span")
  }
  let on = on.map(p => turn.back(p))
  let centre = match decode_id_of(record, "view") {
    Some(id) => self.view_centre(id)
    None => vec2(0.0, 0.0)
  }
  let at = turn.back(at - centre)
  let (offset, text) = if kind.placed_set(on, at, () => {
      outline_of(bodies.picture(view).items, turn).1
    })
    is Some(offset) {
    (offset, None)
  } else {
    kind.placed(on, at)
  }
  require(is_paper_coordinate(offset), "a dimension's offset is on paper")
  record["offset_mm"] = number(offset)
  record["text"] = match text {
    Some(at) => { "at": [number(at.x), number(at.y)] }
    None => "centred"
  }
}

///|
fn decode_id_of(record : Map[String, Json], key : String) -> UInt64? {
  match record.get(key) {
    Some(String(text)) => decode_id(text)
    _ => None
  }
}

///|
/// The drawing with dimension `id`'s record as `change` leaves it.
fn Drawing::changed_dimension(
  self : Drawing,
  id : UInt64,
  change : (Map[String, Json]) -> Unit raise DrawingError,
) -> Drawing raise DrawingError {
  let mut found = false
  let items = self.stored("dimensions")
  for i, item in items {
    if stored_id(item) == Some(id) && item is Object(fields) {
      let fields = fields.copy()
      change(fields)
      ignore(Dimension::read(Json::object(fields)))
      items[i] = Json::object(fields)
      found = true
    }
  }
  if !found {
    raise Invalid("no dimension \{encode_id(id)}")
  }
  self.with_fields([("dimensions", Json::array(items))])
}

///|
/// The drawing with dimension `id`'s line, arc or leader put at `at` on the sheet.
pub fn Drawing::move_dimension(
  self : Drawing,
  id : UInt64,
  at : Vec2,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  self.changed_dimension(id, record => {
    let d = Dimension::read(Json::object(record))
    let resolved = self.resolve(d.view)
    let bodies = self.source_bodies(resolved, () => Ok(bodies))
    let found = bodies.measured(d, resolved)
    self.put_line(record, d.kind, found, resolved, bodies, at)
  })
}

///|
/// The drawing with dimension `id` shown to `decimals`, and with `text` for its own: in it
/// `{value}` is the measured number, and an empty one shows the number alone.
pub fn Drawing::set_dimension(
  self : Drawing,
  id : UInt64,
  decimals? : Int32,
  text? : String,
) -> Drawing raise DrawingError {
  self.changed_dimension(id, record => {
    if decimals is Some(decimals) {
      record["decimals"] = number(decimals.to_double())
    }
    match text {
      Some("") => record.remove("override_text")
      Some(text) => record["override_text"] = Json::string(text)
      None => ()
    }
  })
}

///|
/// The drawing without dimension `id`.
pub fn Drawing::remove_dimension(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let items = self.stored("dimensions")
  let kept = items.filter(item => stored_id(item) != Some(id))
  if kept.length() == items.length() {
    raise Invalid("no dimension \{encode_id(id)}")
  }
  let changes = [("dimensions", Json::array(kept))]
  // A frame or a datum on it goes with it.
  for key in ["feature_frames", "datum_features"] {
    let items = self.stored(key)
    let left = items.filter(item => {
      !(item
      is Object({ "controls": Object({ "dimension": String(on), .. }), .. }) &&
      decode_id(on) == Some(id))
    })
    if left.length() < items.length() {
      changes.push((key, Json::array(left)))
    }
  }
  self.with_fields(changes)
}
