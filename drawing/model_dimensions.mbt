// Ported from crates/engine/src/cmd/drawing_model_dimensions.rs: the model's own dimensions in a
// view. A sketch's dimension is found on the model at the sketch's points, a feature's size between
// the faces the feature made; each is kept only when it reads the model dimension's own value.

///|
/// How far a reading may be from its model dimension's value, for each unit of it, and at least.
const AGREES : Double = 1.0e-6

///|
/// How near the sketch's normal is to the view's for the view to see the sketch face on.
const FACE_ON : Double = 1.0e-9

///|
/// Where a whole circle is picked, in radians from its sketch's x: off the quarter turns.
const ON_CIRCLE : Double = 1.0

///|
/// The most measures one model dimension tries.
const MAX_TRIED : Int32 = 16

///|
/// The most centres one end of a distance tries.
const CENTRES_TRIED : Int32 = 4

///|
/// How far a circle's axis may lean from a sketch's normal.
const ALONG : Double = 1.0e-6

///|
/// One of the model's own dimensions, by what defines it.
#derive(Eq, @debug.Debug)
pub(all) enum ModelDimension {
  /// A sketch's: its feature, and the constraint's own id.
  OfSketch(UInt64, String)
  /// A feature's size, by its label.
  OfFeature(UInt64, String)
}

///|
/// Why a model dimension isn't brought in.
#derive(Eq, @debug.Debug)
pub(all) enum SkipReason {
  AlreadyShown(UInt64)
  NotSupported
  /// A driven sketch dimension measures the sketch.
  Driven
  /// The view doesn't look along the sketch's normal.
  NotFaceOn
  /// No edge, corner or face at its points, or several.
  NotFound
  Unmeasurable
  /// What was found reads another value.
  ValueDiffers
  /// Of a placed component.
  InComponent
  /// This port can't tell; SolidCraft may.
  NotCoveredHere
}

///|
/// Its name as SolidCraft writes it.
pub fn SkipReason::name(self : SkipReason) -> String {
  match self {
    AlreadyShown(_) => "already_shown"
    NotSupported => "not_supported"
    Driven => "driven"
    NotFaceOn => "not_face_on"
    NotFound => "not_found"
    Unmeasurable => "unmeasurable"
    ValueDiffers => "value_differs"
    InComponent => "in_component"
    NotCoveredHere => "not_covered_here"
  }
}

///|
/// What bringing in the model's dimensions came to.
pub struct ModelDimensions {
  /// Each new dimension, and which of the model's it shows.
  added : Array[(UInt64, ModelDimension)]
  skipped : Array[(ModelDimension, SkipReason, String)]
}

///|
/// Raised where a model dimension can't be brought in.
priv suberror Skip {
  Skip(SkipReason, String)
}

///|
/// A drawing dimension to place, and the value it must read.
priv struct Trial {
  kind : Measures
  expected : Double
  /// Kept only when the view shows it at its true size.
  true_size : Bool
}

///|
fn trial(kind : Measures, expected : Double) -> Trial {
  { kind, expected: expected.abs(), true_size: false, }
}

///|
fn ModelDimension::to_json(self : ModelDimension) -> Json {
  match self {
    OfSketch(sketch, constraint) =>
      {
        "sketch": {
          "sketch": number(sketch.to_double()),
          "constraint": Json::string(constraint),
        },
      }
    OfFeature(feature, param) =>
      {
        "feature": {
          "feature": number(feature.to_double()),
          "param": Json::string(param),
        },
      }
  }
}

///|
/// The dimension of the drawing that shows this one of the model's.
fn Drawing::showing(self : Drawing, model : ModelDimension) -> UInt64? {
  for json in self.stored("dimensions") {
    let same = match json {
      Object({ "from_model": Object({ "sketch": Object(own), .. }), .. }) =>
        model is OfSketch(sketch, constraint) &&
        own.get("sketch") is Some(Number(id, ..)) &&
        id == sketch.to_double() &&
        own.get("constraint") is Some(String(name)) &&
        name == constraint
      Object({ "from_model": Object({ "feature": Object(own), .. }), .. }) =>
        model is OfFeature(feature, param) &&
        own.get("feature") is Some(Number(id, ..)) &&
        id == feature.to_double() &&
        own.get("param") is Some(String(name)) &&
        name == param
      _ => false
    }
    if same {
      return stored_id(json)
    }
  }
  None
}

///|
/// The design's own bodies, on which its sketches' points are looked for.
fn Bodies::own_parts(self : Bodies) -> Array[(Part, @build.NamedEdges)] {
  let out = []
  for part in self.parts {
    if part.path.is_empty() && part.own.component == 0UL {
      out.push((part, self.named(part) catch { _ => continue }))
    }
  }
  out
}

///|
fn Part::numbered_edge(
  self : Part,
  named : @build.NamedEdges,
  i : Int32,
) -> ModelEdge raise Skip {
  let name = named.name(i)
  if name == "" {
    raise Skip(NotFound, "edge \{i} has no name")
  }
  { body: self.name, feature: self.feature, name, path: [], }
}

///|
fn Part::at(self : Part, p : Vec3) -> Vec3 {
  self.vector_back(p - self.place.point(vec3(0.0, 0.0, 0.0)))
}

///|
/// Whether edge `i` runs through `p`.
fn runs_through(named : @build.NamedEdges, i : Int32, p : Vec3) -> Bool {
  let tol = point_tolerance(p)
  if named.round(i) is Some(round) {
    let d = p - round.center
    let up = d.dot(round.axis)
    let on = d - round.axis.scale(up)
    if up.abs() > tol || (on.len() - round.radius).abs() > tol {
      return false
    }
    if round.angle >= TAU ||
      p.dist(round.start) <= tol ||
      p.dist(round.end) <= tol {
      return true
    }
    let from = round.start - round.center
    let turn = @det.atan2(from.cross(on).dot(round.axis), from.dot(on))
    return rem_euclid(turn, TAU) <= round.angle
  }
  let points = named.points(i, 48)
  for k in 1..<points.length() {
    if p.dist_to_segment(points[k - 1], points[k]) <= tol {
      return true
    }
  }
  false
}

///|
fn shown_point(p : Vec3) -> String {
  "[\{p.x}, \{p.y}, \{p.z}]"
}

///|
/// The one edge through a point of the design.
fn Bodies::edge_at(self : Bodies, p : Vec3) -> ModelEdge raise Skip {
  let found = []
  for one in self.own_parts() {
    let (part, named) = one
    let q = part.at(p)
    for i in 0..<named.count() {
      if runs_through(named, i, q) {
        found.push((part, named, i))
      }
    }
  }
  match found {
    [(part, named, i)] => part.numbered_edge(named, i)
    [] => raise Skip(NotFound, "no edge at \{shown_point(p)}")
    several =>
      raise Skip(
        NotFound,
        "\{shown_point(p)} is on \{several.length()} edges: give its body and index",
      )
  }
}

///|
/// The corner of a part where these edges end, when it is one: 2 to `MAX_CORNER_EDGES` meet there,
/// or one edge ends alone.
fn Part::corner_of(
  self : Part,
  named : @build.NamedEdges,
  edges : Array[Int32],
) -> ModelPoint? {
  let alone = match edges {
    [i] => named.ends(i) is Some((a, b)) && a != b
    _ => false
  }
  if !alone && !(edges.length() >= 2 && edges.length() <= MAX_CORNER_EDGES) {
    return None
  }
  Some({
    body: self.name,
    feature: self.feature,
    edges: edges.map(i => named.name(i)),
    path: self.path,
    centre: false,
    end: if alone {
      Some(Alone)
    } else {
      None
    },
    found: None,
  })
}

///|
/// The one corner at a point of the design.
fn Bodies::corner_at(self : Bodies, p : Vec3) -> ModelPoint raise Skip {
  let found = []
  for one in self.own_parts() {
    let (part, named) = one
    let q = part.at(p)
    if corners_of(named)
      .iter()
      .find_first(c => c.0.dist(q) <= point_tolerance(p))
      is Some((_, edges)) {
      found.push((part, named, edges))
    }
  }
  match found {
    [(part, named, edges)] => {
      guard part.corner_of(named, edges) is Some(corner) else {
        raise Skip(
          NotFound,
          "\{shown_point(p)} is the end of \{edges.length()} edges: a corner is where 2 to \{MAX_CORNER_EDGES} edges meet, or where one edge ends alone",
        )
      }
      corner
    }
    [] => raise Skip(NotFound, "no corner at \{shown_point(p)}")
    _ =>
      raise Skip(
        NotFound,
        "\{shown_point(p)} is a corner of more than one body: give its edges",
      )
  }
}

///|
/// The design's circular edges about the line through `centre` along the plane's normal, of
/// `radius` when one is given, nearest the plane first.
fn Bodies::rounds_about(
  self : Bodies,
  plane : Plane,
  centre : Vec3,
  radius : Double?,
) -> Array[ModelEdge] {
  let normal = plane.x.cross(plane.y)
  let found = []
  for one in self.own_parts() {
    let (part, named) = one
    for i in 0..<named.count() {
      guard named.round(i) is Some(round) else { continue }
      let r = round.radius
      let d = part.place.point(round.center) - centre
      let aside = (d - normal.scale(d.dot(normal))).len()
      let axis = part.place.vector(round.axis)
      let leans = (axis - normal.scale(axis.dot(normal))).len()
      if leans > ALONG ||
        aside > AGREES * fmax(r.abs(), 1.0) ||
        (
          radius is Some(want) &&
          (r - want).abs() > AGREES * fmax(want.abs(), 1.0)
        ) {
        continue
      }
      let edge = part.numbered_edge(named, i) catch { _ => continue }
      let high = (part.place.point(round.center) - plane.origin)
        .dot(normal)
        .abs()
      found.push((high, found.length(), edge))
    }
  }
  found.sort_by((a, b) => {
    let by = a.0.compare(b.0)
    if by != 0 {
      by
    } else {
      a.1 - b.1
    }
  })
  found.map(f => f.2)
}

///|
/// The cylindrical faces beside a circular edge.
fn Bodies::walls(self : Bodies, edge : ModelEdge) -> Array[ModelEdge] {
  let out : Array[ModelEdge] = []
  for one in self.own_parts() {
    let (part, named) = one
    if part.name != edge.body || part.feature != edge.feature {
      continue
    }
    guard part.own.shape.brep is Some(brep) else { continue }
    for i in 0..<named.count() {
      if named.name(i) != edge.name {
        continue
      }
      for f, face in brep.faces {
        if face.surface is Cylinder(..) &&
          brep.edges[i].uses.iter().any(one => one.face == f) {
          let name = part.own.shape.faces[f].name
          if name != "" && !out.iter().any(w => w.name == name) {
            out.push({ ..edge, name, })
          }
        }
      }
      return out
    }
  }
  out
}

///|
/// The middle of the counter-clockwise arc round `centre` from `a` to `b`.
fn arc_middle(centre : Vec2, a : Vec2, b : Vec2) -> Vec2 {
  let (ra, rb) = (a - centre, b - centre)
  let start = @det.atan2(ra.y, ra.x)
  let end = @det.atan2(rb.y, rb.x)
  let middle = start + rem_euclid(end - start, 2.0 * PI) / 2.0
  centre + vec2(@det.cos(middle), @det.sin(middle)).scale(ra.len())
}

///|
/// The paper direction of a sketch's axis on a view looking along `basis`.
fn paper_way(axis : Vec3, basis : Plane) -> Way {
  let d = vec2(axis.dot(basis.x), axis.dot(basis.y))
  if d.y.abs() <= FACE_ON {
    Horizontal
  } else if d.x.abs() <= FACE_ON {
    Vertical
  } else {
    Along(d)
  }
}

///|
/// How a sketch's dimension becomes a drawing's on a view looking along `basis`: what to try, in
/// turn.
fn Bodies::sketch_trials(
  self : Bodies,
  sketch : @sketch.Sketch,
  plane : Plane,
  c : @sketch.Constraint,
  basis : Plane,
) -> Array[Trial] raise Skip {
  let not_supported = Skip(
    NotSupported,
    "not supported yet: this kind of sketch dimension",
  )
  guard c.kind
    is (Length(..)
    | Distance(..)
    | DistanceX(..)
    | DistanceY(..)
    | PointLineDistance(..)
    | CircleCircleDistance(..)
    | Radius(..)
    | Diameter(..)
    | Angle(..)) else {
    raise not_supported
  }
  if c.driven {
    raise Skip(
      Driven,
      "a driven sketch dimension measures the sketch; it doesn't define the part",
    )
  }
  let normal = plane.x.cross(plane.y)
  let face_on = normal.dot(basis.x.cross(basis.y)).abs() >= 1.0 - FACE_ON
  if !face_on && !(c.kind is CircleCircleDistance(..)) {
    raise Skip(NotFaceOn, "the view doesn't look along the sketch's normal")
  }
  let point = (i : Int32) => {
    match sketch.points.get(i) {
      Some(p) => p.pos
      None => raise Skip(NotFound, "the sketch has no point \{i}")
    }
  }
  let curve = (i : Int32) => sketch.curves.get(i).map(c => c.kind)
  let line = (i : Int32) => {
    guard curve(i) is Some(Line(a~, b~)) else {
      raise Skip(NotFound, "the sketch's curve \{i} is not a line")
    }
    (point(a), point(b))
  }
  let world = (p : Vec2) => {
    plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y)
  }
  let middle = (i : Int32) => {
    let (a, b) = line(i)
    world((a + b).scale(0.5))
  }
  // A point of a circle, off the quarter turns, or the middle of an arc.
  let on_round = (i : Int32) => {
    match curve(i) {
      Some(Circle(c~, r~)) =>
        world(
          point(c) + vec2(@det.cos(ON_CIRCLE), @det.sin(ON_CIRCLE)).scale(r),
        )
      Some(Arc(c~, a~, b~)) => world(arc_middle(point(c), point(a), point(b)))
      Some(Ellipse(..)) => raise not_supported
      _ =>
        raise Skip(
          NotFound,
          "the sketch's curve \{i} is not a circle or an arc",
        )
    }
  }
  // The edge of a circle or an arc: at the sketch's plane, else off it about the same axis.
  let round = (i : Int32) => {
    let at = on_round(i)
    [self.edge_at(at)] catch {
      why => {
        let (centre, radius) = match curve(i) {
          Some(Circle(c~, r~)) => (point(c), r)
          Some(Arc(c~, a~, ..)) => (point(c), point(c).dist(point(a)))
          _ => raise why
        }
        let found = self.rounds_about(plane, world(centre), Some(radius))
        if found.is_empty() {
          raise why
        }
        found
      }
    }
  }
  // A sketch's point on the model: a corner, else the centre of the circles about it.
  let ends = (p : Int32) => {
    let at = world(point(p))
    [self.corner_at(at)] catch {
      why => {
        if !sketch.curves
          .iter()
          .any(c => {
            match c.kind {
              Circle(c~, ..) | Arc(c~, ..) => c == p
              _ => false
            }
          }) {
          raise why
        }
        let found = self.rounds_about(plane, at, None)
        if found.is_empty() {
          raise why
        }
        found
        .iter()
        .take(CENTRES_TRIED)
        .map(edge => {
          (
            {
              body: edge.body,
              feature: edge.feature,
              edges: [edge.name],
              path: [],
              centre: true,
              end: None,
              found: None,
            } : ModelPoint)
        })
        .collect()
      }
    }
  }
  let between = (p : Int32, q : Int32, way : Way, value : Double) => {
    let (from, to) = (ends(p), ends(q))
    let out = []
    for a in from {
      for b in to {
        out.push(trial(Linear(a, b, way, as_model=false), value))
      }
    }
    out
  }
  match c.kind {
    Length(l~, value~) =>
      [trial(Length(self.edge_at(middle(l)), Aligned, as_model=false), value)]
    Distance(p~, q~, value~) => between(p, q, Aligned, value)
    DistanceX(p~, q~, value~) => between(p, q, paper_way(plane.x, basis), value)
    DistanceY(p~, q~, value~) => between(p, q, paper_way(plane.y, basis), value)
    PointLineDistance(p~, l~, value~) => {
      // To an end of the line, square to it: the nearer, or the other when that isn't a corner.
      let (at, (start, end)) = (point(p), line(l))
      let square = (end - start).perp()
      let square = plane.x.scale(square.x) + plane.y.scale(square.y)
      let ends = if at.dist(start) <= at.dist(end) {
        (start, end)
      } else {
        (end, start)
      }
      let from = self.corner_at(world(at))
      let to = self.corner_at(world(ends.0)) catch {
        first => self.corner_at(world(ends.1)) catch { _ => raise first }
      }
      [trial(Linear(from, to, paper_way(square, basis), as_model=false), value)]
    }
    CircleCircleDistance(a~, b~, value~, circles~, axis~) => {
      if !(axis is Aligned) {
        raise Skip(
          NotSupported,
          "not supported yet: a dimension between two circles along x or y has no drawing dimension between their walls; one along the line through their centres does",
        )
      }
      if face_on {
        raise Skip(
          NotSupported,
          "not supported yet on a view that sees the circles face on: a drawing has no dimension between two circles' edges there; a view that sees their walls side on takes it",
        )
      }
      let walls_of = (i : Int32) => {
        let found = self.walls(self.edge_at(on_round(i)))
        if found.is_empty() {
          raise Skip(
            NotFound,
            "the edge of the sketch's curve \{i} on the model has no cylinder beside it",
          )
        }
        found
      }
      let (walls_a, walls_b) = (walls_of(a), walls_of(b))
      // Which outline of each wall, whether the far one: nested circles take both ways round.
      let sides : Array[(Bool, Bool)] = match circles {
        Apart | Crossing => [(false, false)]
        Nested => [(false, true), (true, false)]
        Overall => [(true, true)]
        FarA => [(true, false)]
        FarB => [(false, true)]
      }
      let out = []
      for side in sides {
        for a in walls_a {
          for b in walls_b {
            out.push({
              ..trial(
                Outlines(
                  { face: a, far: side.0, },
                  { face: b, far: side.1, },
                  Aligned,
                ),
                value,
              ),
              true_size: true,
            })
          }
        }
      }
      out
    }
    Radius(c~, value~) =>
      round(c).map(edge => trial(Radial(edge, diameter=false), value))
    Diameter(c~, value~) =>
      round(c).map(edge => trial(Radial(edge, diameter=true), value))
    Angle(a~, b~, value~, ..) => {
      let between = rem_euclid(value.abs(), PI)
      let a = ModelLine::Edge(self.edge_at(middle(a)))
      let b = ModelLine::Edge(self.edge_at(middle(b)))
      [
        trial(
          Angle(a, b, as_model=false, other_side=between > PI / 2.0),
          between,
        ),
      ]
    }
    _ => raise not_supported
  }
}

///|
/// A feature's size as the distance between two faces it made, each one whole face of one body.
fn Bodies::faces_apart(
  self : Bodies,
  names : (String) -> Bool,
  expected : Double,
  lost : String,
) -> Array[Trial] raise Skip {
  for part in self.parts {
    if !part.path.is_empty() || part.own.component != 0UL {
      continue
    }
    let faces = part.own.shape.faces.filter(face => names(face.name))
    if faces is [a, b] && a.name != b.name {
      let face = (name : String) => {
        ({ body: part.name, feature: part.feature, name, path: [], } : ModelEdge)
      }
      return [trial(Faces(face(a.name), face(b.name), Aligned), expected)]
    }
  }
  raise Skip(NotFound, lost)
}

///|
/// A round's size: a circular edge of that radius on a face the feature made, and unless it is a
/// fillet's, the diameter between the outlines of such a wall it made.
fn Bodies::round_trials(
  self : Bodies,
  feature : UInt64,
  label : String,
  expected : Double,
  diameter~ : Bool,
  wall~ : Bool,
) -> Array[Trial] raise Skip {
  let radius = if diameter { expected / 2.0 } else { expected }
  let near = (r : Double) => {
    (r - radius).abs() <= AGREES * fmax(radius.abs(), 1.0)
  }
  for one in self.own_parts() {
    let (part, named) = one
    guard part.own.shape.brep is Some(brep) else { continue }
    let made = (f : Int32) => {
      face_maker(part.own.shape.faces[f].name) == Some(feature)
    }
    for i in 0..<named.count() {
      guard named.round(i) is Some(round) &&
        near(round.radius) &&
        brep.edges[i].uses.iter().any(one => made(one.face)) else {
        continue
      }
      let edge = part.numbered_edge(named, i)
      let out = [trial(Radial(edge, diameter~), expected)]
      if wall {
        for f, face in brep.faces {
          if made(f) && face.surface is Cylinder(radius=r, ..) && near(r) {
            let name = part.own.shape.faces[f].name
            out.push(trial(Cylinder({ ..edge, name, }), 2.0 * radius))
            break
          }
        }
      }
      return out
    }
  }
  raise Skip(
    NotFound,
    "no circular edge of that size on a face it made: its \{label} isn't found on the model",
  )
}

///|
/// Whether the outlines at the ends of a dimension lie at one depth, their walls side by side.
fn at_true_size(found : Measured, basis : Plane) -> Bool {
  guard found.points is [a0, a1, b0, b1] else { return false }
  let (ua, ub) = ((a1 - a0).normalized(), (b1 - b0).normalized())
  guard (ua, ub) is (Some(ua), Some(ub)) else { return false }
  let square = b0 - a0 - ua.scale((b0 - a0).dot(ua))
  ua.cross(ub).len() <= PARALLEL_SIN &&
  square.dot(basis.x.cross(basis.y)).abs() <= PARALLEL_SIN * square.len()
}

///|
/// The model's own dimensions brought into a view as dimensions of the drawing: each where a new
/// dimension goes, and only one that reads the model's value there. One the drawing already shows
/// is skipped. `sketch`, `feature` and `body` leave the others out: a feature's take the sketches it
/// uses with it, a body's those of the features that made it.
pub fn Drawing::add_model_dimensions(
  self : Drawing,
  view : UInt64,
  model : @build.Model,
  bodies : Bodies,
  ids : IdSource,
  lettering? : Lettering,
  sketch? : UInt64,
  feature? : UInt64,
  body? : String,
) -> (Drawing, ModelDimensions) raise DrawingError {
  guard self.view(view) is Some(_) else {
    raise Invalid("the drawing has no view \{encode_id(view)}")
  }
  let resolved = self.resolve(view)
  let own = self.source_bodies(resolved, () => Ok(bodies))
  if own.unfolded {
    raise Invalid(NO_MODEL_EDGES)
  }
  guard design_root(model.design).get("features") is Some(Array(features)) else {
    return (self, { added: [], skipped: [], })
  }
  let mut drawing = self
  let added = []
  let skipped = []
  let bring = (what : ModelDimension, trials : () -> Array[Trial] raise Skip) => {
    if drawing.showing(what) is Some(id) {
      skipped.push(
        (what, AlreadyShown(id), "dimension \{encode_id(id)} shows it"),
      )
      return
    }
    let all = trials() catch {
      Skip(reason, why) => {
        skipped.push((what, reason, why))
        return
      }
    }
    let mut first : (SkipReason, String)? = None
    for i, one in all {
      if i >= MAX_TRIED {
        break
      }
      try {
        let (next, id) = drawing.place_model_dimension(
          view,
          resolved,
          what,
          one,
          own,
          bodies,
          ids,
          lettering?,
        )
        drawing = next
        added.push((id, what))
        return
      } catch {
        Skip(reason, why) => if first is None { first = Some((reason, why)) }
      }
    }
    let (reason, why) = first.unwrap_or(
      (NotFound, "its ends give nothing to measure"),
    )
    skipped.push((what, reason, why))
  }
  // The features that made the asked body's faces.
  let makers : Array[UInt64]? = match body {
    None => None
    Some(name) => {
      guard bodies.parts
        .iter()
        .find_first(p => p.path.is_empty() && p.name == name)
        is Some(part) else {
        raise Invalid("the design has no body `\{name}`")
      }
      let out = [part.feature]
      for face in part.own.shape.faces {
        if face_maker(face.name) is Some(f) && !out.contains(f) {
          out.push(f)
        }
      }
      Some(out)
    }
  }
  let outcomes = model.features()
  for json in features {
    guard json is Object({ "id": Number(id, ..), .. } as fields) else {
      continue
    }
    let id = id.to_uint64()
    let kind = match fields.get("type") {
      Some(String(kind)) => kind
      _ => ""
    }
    let component = match fields.get("component") {
      Some(Number(c, ..)) => c != 0.0
      _ => false
    }
    let elsewhere = Skip(
      InComponent,
      "not supported yet: a sketch or feature of a component placed through an occurrence",
    )
    let id_is = (asked : UInt64?) => asked is None || asked == Some(id)
    if kind == "sketch" {
      let wanted = id_is(sketch) &&
        (id_is(feature) || uses_sketch(features, feature.unwrap_or(0UL), id)) &&
        (
          makers is None ||
          makers.unwrap_or([]).iter().any(f => uses_sketch(features, f, id))
        )
      if !wanted {
        continue
      }
      let outcome = outcomes.iter().find_first(o => o.id == id)
      // One that isn't in the model now still says what it would have brought.
      let drawn = match model.sketch_now(id) {
        Some(now) => now
        None =>
          @sketch.Sketch::from_json(fields.get("sketch").unwrap_or(null)) catch {
            _ => continue
          }
      }
      for c in drawn.constraints {
        if c.kind.value() is None {
          continue
        }
        bring(OfSketch(id, c.id), () => {
          if component {
            raise elsewhere
          }
          guard outcome is Some({ outcome: Sketch(plane~, ..), .. }) else {
            raise Skip(
              NotFound,
              "the sketch isn't in the model now: it is suppressed, rolled back or failed",
            )
          }
          bodies.sketch_trials(drawn, plane, c, resolved.basis)
        })
      }
      continue
    }
    if sketch is Some(_) ||
      !id_is(feature) ||
      (makers is Some(makers) && !makers.contains(id)) {
      continue
    }
    let inputs = @inputs.inputs(json) catch { _ => [] }
    for input in inputs {
      let label = input.label
      if label == "" ||
        !(input.role is Value) ||
        !(input.kind is (Length | Angle)) {
        continue
      }
      bring(OfFeature(id, label), () => {
        if component {
          raise elsewhere
        }
        guard (kind, label)
          is (("extrude", "Distance")
          | ("box", "Length" | "Width" | "Height")
          | ("cylinder", "Height" | "Radius")
          | ("fillet", "Radius")
          | ("hole", "Diameter")) else {
          raise Skip(NotSupported, "not supported yet: a feature's \{label}")
        }
        let own = Map([(label, Json::string(input.expr))])
        let value = HoleInputs::of(model.design, own).size(
          own,
          label,
          Length,
          1.0e12,
        ) catch {
          _ => None
        }
        guard value is Some(value) else {
          raise Skip(NotFound, "its \{label} doesn't evaluate")
        }
        let apart = (a : String, b : String) => {
          let (a, b) = ("F\{id}:\{a}", "F\{id}:\{b}")
          bodies.faces_apart(
            name => name == a || name == b,
            value,
            "its two faces aren't each one face of one body",
          )
        }
        match (kind, label) {
          ("extrude", _) =>
            bodies.faces_apart(
              name => {
                ["start", "end", "top", "bottom"].any(cap => {
                  name == "F\{id}:\{cap}"
                })
              },
              value,
              "its two caps aren't each one face of one body",
            )
          ("box", "Length") => apart("-x", "+x")
          ("box", "Width") => apart("-y", "+y")
          ("box", _) => apart("-z", "+z")
          ("cylinder", "Height") => apart("bottom", "top")
          ("cylinder", _) =>
            bodies.round_trials(id, label, value, diameter=false, wall=true)
          ("hole", _) =>
            bodies.round_trials(id, label, value, diameter=true, wall=true)
          _ => bodies.round_trials(id, label, value, diameter=false, wall=false)
        }
      })
    }
  }
  (drawing, { added, skipped, })
}

///|
/// Whether feature `user` is made from sketch `sketch`.
fn uses_sketch(features : Array[Json], user : UInt64, sketch : UInt64) -> Bool {
  letrec names = (json : Json, key : String) => {
    match json {
      Number(x, ..) => key.contains("sketch") && x == sketch.to_double()
      Array(items) => items.iter().any(one => names(one, key))
      Object(fields) => {
        for key, one in fields {
          if names(one, key) {
            return true
          }
        }
        false
      }
      _ => false
    }
  }
  features.iter().any(f => stored_id_number(f) == Some(user) && names(f, ""))
}

///|
fn stored_id_number(json : Json) -> UInt64? {
  match json {
    Object({ "id": Number(id, ..), .. }) => Some(id.to_uint64())
    _ => None
  }
}

///|
/// The drawing with one model dimension on a view, when the view measures it and reads its value.
fn Drawing::place_model_dimension(
  self : Drawing,
  view : UInt64,
  resolved : ResolvedView,
  what : ModelDimension,
  one : Trial,
  own : Bodies,
  bodies : Bodies,
  ids : IdSource,
  lettering? : Lettering,
) -> (Drawing, UInt64) raise Skip {
  let failed = (e : DrawingError) => {
    match e {
      NotYet(_) => Skip(NotCoveredHere, e.message())
      _ => Skip(Unmeasurable, e.message())
    }
  }
  let (next, id) = self.add_measures(
    view,
    one.kind,
    { ..NewDimension::usual(), decimals: 2, },
    bodies,
    ids,
    lettering?,
    clear_ends=false,
  ) catch {
    e => raise failed(e)
  }
  let json = next.record_of(Dimension, id)
  let found = own.measured(Dimension::read(json), resolved) catch {
    e => raise failed(e)
  }
  if one.true_size && !at_true_size(found, resolved.basis) {
    raise Skip(Unmeasurable, "the view doesn't show it at its true size")
  }
  let expected = one.expected
  if !((found.value - expected).abs() <= AGREES * fmax(expected.abs(), 1.0)) {
    let shown = (v : Double) => {
      if one.kind is Angle(_, _, ..) {
        "\{fixed(v * 180.0 / PI, 2)}°"
      } else {
        "\{fixed(v, 2)} mm"
      }
    }
    raise Skip(
      ValueDiffers,
      "what it found reads \{shown(found.value)}, the model dimension is \{shown(expected)}",
    )
  }
  let next = next.changed_dimension(id, record => {
    record["from_model"] = what.to_json()
  }) catch {
    e => raise failed(e)
  }
  (next, id)
}
