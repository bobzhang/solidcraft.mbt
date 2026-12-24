// Reading a sketch as a design file has it. Ported from what `crates/sketch/src`
// derives for its types with `serde`: which fields may be missing and what they are
// then, and what a value may be. A field nothing here knows is not an error, as in
// the original; what is read tells of it.

///|
/// Unknown fields that are told of, at most.
const MAX_UNKNOWN : Int32 = 100

///|
/// Where a value is in the file, and what the reading found.
priv struct Place {
  path : String
  unknown : Array[String]
  /// A design is opened: what is measured has the bounds a design has.
  strict : Bool
}

///|
fn Place::at(self : Place, key : String) -> Place {
  {
    ..self,
    path: if self.path.is_empty() {
      key
    } else {
      "\{self.path}.\{key}"
    },
  }
}

///|
fn Place::item(self : Place, i : Int32) -> Place {
  { ..self, path: "\{self.path}[\{i}]", }
}

///|
fn[T] Place::fail(self : Place, why : String) -> T raise SketchError {
  raise Invalid(if self.path.is_empty() { why } else { "\{self.path}: \{why}" })
}

///|
/// An object being read: the fields asked for are known, the rest is not.
priv struct In {
  fields : Map[String, Json]
  known : Set[String]
  place : Place
}

///|
fn Place::object(self : Place, value : Json) -> In raise SketchError {
  match value {
    Object(fields) => { fields, known: Set([]), place: self, }
    _ => self.fail("expected an object")
  }
}

///|
/// The field, which is known from now on.
fn In::get(self : In, key : String) -> Json? {
  self.known.insert(key)
  self.fields.get(key)
}

///|
fn In::must(self : In, key : String) -> Json raise SketchError {
  match self.get(key) {
    Some(v) => v
    None => self.place.fail("missing field `\{key}`")
  }
}

///|
/// Tell of the fields nothing asked for.
fn In::done(self : In) -> Unit {
  for key in self.fields.keys() {
    if !self.known.contains(key) && self.place.unknown.length() < MAX_UNKNOWN {
      self.place.unknown.push(self.place.at(key).path)
    }
  }
}

///|
/// `done` for a record that has no other fields in a design.
fn In::only(self : In) -> Unit raise SketchError {
  if self.place.strict && self.fields.keys().any(k => !self.known.contains(k)) {
    self.place.fail("unexpected fields")
  }
  self.done()
}

///|
fn number_text(value : Json) -> String {
  match value {
    Number(_, repr=Some(text)) => text
    Number(x, ..) => @jsontext.number(x)
    _ => ""
  }
}

///|
fn Place::text(self : Place, value : Json) -> String raise SketchError {
  match value {
    String(s) => s
    _ => self.fail("expected a string")
  }
}

///|
fn Place::flag(self : Place, value : Json) -> Bool raise SketchError {
  match value {
    True => true
    False => false
    _ => self.fail("expected true or false")
  }
}

///|
fn Place::real(self : Place, value : Json) -> Double raise SketchError {
  match value {
    Number(x, ..) =>
      if !@values.is_finite(x) || (self.strict && x.abs() > MAX_REAL) {
        self.fail("the number \{number_text(value)} is out of range")
      } else {
        x
      }
    _ => self.fail("expected a number")
  }
}

///|
/// A whole number of at most `most`: written without a point or an exponent.
fn Place::unsigned(
  self : Place,
  value : Json,
  most : UInt64,
) -> UInt64 raise SketchError {
  let digits = match value {
    Number(_, repr=Some(text)) => text
    Number(x, ..) if x >= 0.0 && x <= 9007199254740992.0 && x == x.floor() =>
      x.to_uint64().to_string()
    _ => ""
  }
  let mut n = 0UL
  let mut good = !digits.is_empty()
  for c in digits {
    guard c is ('0'..<='9') else {
      good = false
      break
    }
    let d = (c.to_int() - '0'.to_int()).to_uint64()
    if n > (most - d) / 10UL {
      return self.fail("the number \{digits} is out of range")
    }
    n = n * 10UL + d
  }
  if good {
    n
  } else {
    self.fail("expected a whole number")
  }
}

///|
/// An index or a count.
fn Place::whole(self : Place, value : Json) -> Int32 raise SketchError {
  self.unsigned(value, 2147483647UL).to_int()
}

///|
fn Place::byte(self : Place, value : Json) -> Int32 raise SketchError {
  self.unsigned(value, 255UL).to_int()
}

///|
fn[T] Place::list(
  self : Place,
  value : Json,
  f : (Place, Json) -> T raise SketchError,
) -> Array[T] raise SketchError {
  guard value is Array(items) else { return self.fail("expected a list") }
  let out = []
  for i, item in items {
    out.push(f(self.item(i), item))
  }
  out
}

///|
fn Place::strings(
  self : Place,
  value : Json,
) -> Array[String] raise SketchError {
  self.list(value, (at, s) => at.text(s))
}

///|
/// A list of exactly two.
fn Place::pair(self : Place, value : Json) -> (Json, Json) raise SketchError {
  match value {
    Array([a, b]) => (a, b)
    _ => self.fail("expected a list of 2")
  }
}

///|
fn Place::vec2(self : Place, value : Json) -> @values.Vec2 raise SketchError {
  let (x, y) = self.pair(value)
  @values.vec2(self.item(0).real(x), self.item(1).real(y))
}

///|
fn Place::vec3(self : Place, value : Json) -> @values.Vec3 raise SketchError {
  match value {
    Array([x, y, z]) =>
      {
        x: self.item(0).real(x),
        y: self.item(1).real(y),
        z: self.item(2).real(z),
      }
    _ => self.fail("expected a list of 3")
  }
}

///|
/// The field read by `f`.
fn[T] In::read(
  self : In,
  key : String,
  f : (Place, Json) -> T raise SketchError,
) -> T raise SketchError {
  f(self.place.at(key), self.must(key))
}

///|
/// The field read by `f`, or `default` when it is missing.
fn[T] In::read_or(
  self : In,
  key : String,
  default : T,
  f : (Place, Json) -> T raise SketchError,
) -> T raise SketchError {
  match self.get(key) {
    Some(v) => f(self.place.at(key), v)
    None => default
  }
}

///|
/// The field read by `f`; nothing when it is missing or null.
fn[T] In::read_some(
  self : In,
  key : String,
  f : (Place, Json) -> T raise SketchError,
) -> T? raise SketchError {
  match self.get(key) {
    None | Some(Null) => None
    Some(v) => Some(f(self.place.at(key), v))
  }
}

///|
fn In::text(self : In, key : String) -> String raise SketchError {
  self.read(key, (at, v) => at.text(v))
}

///|
fn In::some_text(self : In, key : String) -> String? raise SketchError {
  self.read_some(key, (at, v) => at.text(v))
}

///|
fn In::real(self : In, key : String) -> Double raise SketchError {
  self.read(key, (at, v) => at.real(v))
}

///|
fn In::whole(self : In, key : String) -> Int32 raise SketchError {
  self.read(key, (at, v) => at.whole(v))
}

///|
/// False when it is missing.
fn In::flag(self : In, key : String) -> Bool raise SketchError {
  self.read_or(key, false, (at, v) => at.flag(v))
}

///|
fn In::must_flag(self : In, key : String) -> Bool raise SketchError {
  self.read(key, (at, v) => at.flag(v))
}

///|
fn In::strings(self : In, key : String) -> Array[String] raise SketchError {
  self.read(key, (at, v) => at.strings(v))
}

///|
/// Empty when it is missing.
fn[T] In::list(
  self : In,
  key : String,
  f : (Place, Json) -> T raise SketchError,
) -> Array[T] raise SketchError {
  self.read_or(key, [], (at, v) => at.list(v, f))
}

///|
/// The field as one of the words `named` knows, or `default` when it is missing.
fn[T] In::word(
  self : In,
  key : String,
  default : T,
  named : (String) -> T?,
) -> T raise SketchError {
  self.read_or(key, default, (at, v) => at.word(v, named))
}

///|
fn[T] Place::word(
  self : Place,
  value : Json,
  named : (String) -> T?,
) -> T raise SketchError {
  let word = self.text(value)
  match named(word) {
    Some(t) => t
    None => self.fail("unknown variant `\{word}`")
  }
}

///|
fn Place::walk(
  self : Place,
  value : Json,
) -> Array[(String, Bool)] raise SketchError {
  self.list(value, (at, v) => {
    let (id, forward) = at.pair(v)
    (at.item(0).text(id), at.item(1).flag(forward))
  })
}

///|
fn Place::point(self : Place, value : Json) -> SPoint raise SketchError {
  let o = self.object(value)
  let point : SPoint = {
    id: o.text("id"),
    pos: o.read("pos", (at, v) => at.vec2(v)),
    fixed: o.flag("fixed"),
    link: o.some_text("link"),
    exprs: o.read_some("exprs", (at, v) => {
      let e = at.object(v)
      let exprs : PointExprs = { x: e.some_text("x"), y: e.some_text("y"), }
      e.done()
      exprs
    }),
    construction: o.flag("construction"),
  }
  o.done()
  point
}

///|
fn In::curve_kind(self : In) -> CurveKind raise SketchError {
  match self.text("type") {
    "line" => Line(a=self.whole("a"), b=self.whole("b"))
    "circle" => Circle(c=self.whole("c"), r=self.real("r"))
    "arc" => Arc(c=self.whole("c"), a=self.whole("a"), b=self.whole("b"))
    "ellipse" => Ellipse(c=self.whole("c"), m=self.whole("m"), r=self.real("r"))
    "spline" => {
      let whole = (at : Place, v : Json) => at.whole(v)
      let real = (at : Place, v : Json) => at.real(v)
      Spline(
        pts=self.read("pts", (at, v) => at.list(v, whole)),
        control=self.flag("control"),
        degree=self.read_or("degree", 3, (at, v) => at.byte(v)),
        periodic=self.flag("periodic"),
        nurbs=self.read_some("nurbs", (at, v) => {
          let n = at.object(v)
          let own : Nurbs = {
            knots: n.read("knots", (at, v) => at.list(v, real)),
            weights: n.list("weights", real),
          }
          n.done()
          own
        }),
        handles=self.list("handles", whole),
      )
    }
    "conic" =>
      Conic(
        a=self.whole("a"),
        b=self.whole("b"),
        apex=self.whole("apex"),
        rho=self.real("rho"),
      )
    other => self.place.fail("unknown variant `\{other}`")
  }
}

///|
fn Place::curve(self : Place, value : Json) -> Curve raise SketchError {
  let o = self.object(value)
  let curve : Curve = {
    id: o.text("id"),
    kind: o.curve_kind(),
    construction: o.flag("construction"),
    reversed: o.flag("reversed"),
    link: o.some_text("link"),
    centerline: o.flag("centerline"),
    fixed: o.flag("fixed"),
    infinite: o.flag("infinite"),
    spline_handle_of: o.some_text("spline_handle_of"),
    spline_control_polygon_of: o.some_text("spline_control_polygon_of"),
    cut_from: o.some_text("cut_from"),
  }
  o.done()
  curve
}

///|
fn LinearAxis::from_word(word : String) -> LinearAxis? {
  match word {
    "aligned" => Some(Aligned)
    "horizontal" => Some(Horizontal)
    "vertical" => Some(Vertical)
    _ => None
  }
}

///|
fn TwoCircles::from_word(word : String) -> TwoCircles? {
  match word {
    "apart" => Some(Apart)
    "crossing" => Some(Crossing)
    "nested" => Some(Nested)
    "overall" => Some(Overall)
    "far_a" => Some(FarA)
    "far_b" => Some(FarB)
    _ => None
  }
}

///|
fn In::constraint_kind(o : In) -> ConstraintKind raise SketchError {
  fn i(key : String) -> Int32 raise SketchError {
    o.whole(key)
  }

  fn axis() -> LinearAxis raise SketchError {
    o.word("axis", LinearAxis::Aligned, LinearAxis::from_word)
  }

  match o.text("type") {
    "pattern_point" =>
      PatternPoint(
        p=i("p"),
        q=i("q"),
        center=o.read_some("center", (at, v) => at.whole(v)),
        angle=o.real("angle"),
        offset=o.read("offset", (at, v) => at.vec2(v)),
        directions=o.read_or("directions", [None, None], (at, v) => {
          let (a, b) = at.pair(v)
          let one = (at : Place, v : Json) => {
            if v is Null {
              None
            } else {
              let (l, along) = at.pair(v)
              Some((at.item(0).whole(l), at.item(1).vec2(along)))
            }
          }
          [one(at.item(0), a), one(at.item(1), b)]
        }),
      )
    "pattern_radius" => PatternRadius(a=i("a"), b=i("b"))
    "coincident" => Coincident(p=i("p"), q=i("q"))
    "point_on_curve" => PointOnCurve(p=i("p"), c=i("c"))
    "point_along" => PointAlong(p=i("p"), c=i("c"), at=o.real("at"))
    "horizontal" => Horizontal(l=i("l"))
    "vertical" => Vertical(l=i("l"))
    "horizontal_points" => HorizontalPoints(p=i("p"), q=i("q"))
    "vertical_points" => VerticalPoints(p=i("p"), q=i("q"))
    "parallel" => Parallel(a=i("a"), b=i("b"))
    "perpendicular" => Perpendicular(a=i("a"), b=i("b"))
    "collinear" => Collinear(a=i("a"), b=i("b"))
    "tangent" => Tangent(a=i("a"), b=i("b"))
    "smooth" => Smooth(a=i("a"), b=i("b"))
    "equal" => Equal(a=i("a"), b=i("b"))
    "concentric" => Concentric(a=i("a"), b=i("b"))
    "midpoint" => Midpoint(p=i("p"), l=i("l"))
    "symmetric" => Symmetric(p=i("p"), q=i("q"), l=i("l"))
    "symmetric_lines" => SymmetricLines(a=i("a"), b=i("b"), l=i("l"))
    "fix" => Fix(p=i("p"))
    "pierce" =>
      Pierce(
        p=i("p"),
        sketch=o.read("sketch", (at, v) => at.unsigned(v, 0xffffffffffffffffUL)),
        curve=o.text("curve"),
        plane=o.read("plane", (at, v) => {
          let p = at.object(v)
          let vec = (at : Place, v : Json) => at.vec3(v)
          let plane : @values.Plane = {
            origin: p.read("origin", vec),
            x: p.read("x_dir", vec),
            y: p.read("y_dir", vec),
          }
          p.done()
          plane
        }),
        world=o.read("world", (at, v) => at.list(v, (at, v) => at.vec3(v))),
      )
    "distance" => Distance(p=i("p"), q=i("q"), value=o.real("value"))
    "distance_x" => DistanceX(p=i("p"), q=i("q"), value=o.real("value"))
    "distance_y" => DistanceY(p=i("p"), q=i("q"), value=o.real("value"))
    "point_line_distance" =>
      PointLineDistance(p=i("p"), l=i("l"), value=o.real("value"))
    "line_circle_distance" =>
      LineCircleDistance(
        l=i("l"),
        c=i("c"),
        value=o.real("value"),
        inside=o.flag("inside"),
        far=o.flag("far"),
      )
    "point_circle_distance" =>
      PointCircleDistance(
        p=i("p"),
        c=i("c"),
        value=o.real("value"),
        inside=o.flag("inside"),
        far=o.flag("far"),
        axis=axis(),
      )
    "circle_circle_distance" =>
      CircleCircleDistance(
        a=i("a"),
        b=i("b"),
        value=o.real("value"),
        circles=o.word("circles", TwoCircles::Apart, TwoCircles::from_word),
        axis=axis(),
      )
    "length" => Length(l=i("l"), value=o.real("value"))
    "line_angle" => LineAngle(l=i("l"), value=o.real("value"))
    "arc_sweep" => ArcSweep(c=i("c"), value=o.real("value"))
    "slot_overall_length" =>
      SlotOverallLength(a=i("a"), b=i("b"), value=o.real("value"))
    "radius" => Radius(c=i("c"), value=o.real("value"))
    "diameter" => Diameter(c=i("c"), value=o.real("value"))
    "angle" =>
      Angle(a=i("a"), b=i("b"), value=o.real("value"), flip=o.flag("flip"))
    "arc_length" => ArcLength(c=i("c"), value=o.real("value"))
    "linear_diameter" =>
      LinearDiameter(p=i("p"), l=i("l"), value=o.real("value"))
    "offset_distance" =>
      OffsetDistance(
        output=o.text("output"),
        value=o.real("value"),
        reverse=o.flag("reverse"),
      )
    "pattern_spacing" =>
      PatternSpacing(
        pattern=o.text("pattern"),
        second=o.flag("second"),
        value=o.real("value"),
      )
    other => o.place.fail("unknown variant `\{other}`")
  }
}

///|
fn Place::tolerance(
  self : Place,
  value : Json,
) -> DimensionTolerance raise SketchError {
  // The fields say which of the three it is, so there may be no others.
  guard value is Object(fields) else { return self.fail("expected an object") }
  let o = self.object(value)
  let has = (keys : Array[String]) => {
    fields.length() == keys.length() && keys.all(k => fields.contains(k))
  }
  if has(["plus", "minus"]) {
    PlusMinus(plus=o.real("plus"), minus=o.real("minus"))
  } else if has(["upper", "lower"]) {
    Limits(upper=o.real("upper"), lower=o.real("lower"))
  } else if has(["fit"]) {
    Fit(o.text("fit"))
  } else {
    self.fail("a tolerance has plus and minus, upper and lower, or fit")
  }
}

///|
fn Place::constraint(
  self : Place,
  value : Json,
) -> Constraint raise SketchError {
  let o = self.object(value)
  let constraint : Constraint = {
    id: o.text("id"),
    kind: o.constraint_kind(),
    param: o.some_text("param"),
    driven: o.flag("driven"),
    driven_param: o.some_text("driven_param"),
    text: o.read_some("text", (at, v) => at.vec2(v)),
    tolerance: o.read_some("tolerance", (at, v) => at.tolerance(v)),
    role: o.word("role", DimensionRole::Normal, word => {
      match word {
        "normal" => Some(DimensionRole::Normal)
        "auxiliary" => Some(Auxiliary)
        "exact" => Some(Exact)
        _ => None
      }
    }),
    count: o.read_some("count", (at, v) => {
      at.unsigned(v, 4294967295UL).to_uint()
    }),
  }
  o.done()
  constraint
}

///|
fn PatternAlignment::from_word(word : String) -> PatternAlignment? {
  match word {
    "left" => Some(Left)
    "center" => Some(Center)
    "right" => Some(Right)
    _ => None
  }
}

///|
fn Place::pattern_kind(
  self : Place,
  value : Json,
) -> SketchPatternKind raise SketchError {
  let o = self.object(value)
  fn alignment(key : String) -> PatternAlignment raise SketchError {
    o.word(key, PatternAlignment::Right, PatternAlignment::from_word)
  }

  fn row(key : String) -> SketchPatternRow raise SketchError {
    o.read_or(key, SketchPatternRow::plain(), (at, v) => {
      let r = at.object(v)
      let row : SketchPatternRow = {
        distance: r.word(
          "distance",
          PatternDistance::CountSpacing,
          PatternDistance::from_word,
        ),
        extent: r.some_text("extent"),
        spacing_list: r.list("spacing_list", (at, v) => at.text(v)),
        copy_at_end: r.flag("copy_at_end"),
        offsets: r.list("offsets", (at, v) => at.real(v)),
      }
      r.done()
      row
    })
  }

  let kind : SketchPatternKind = match o.text("type") {
    "circular" =>
      Circular({
        center: o.text("center"),
        count: o.whole("count"),
        angle: o.real("angle"),
        alignment: alignment("alignment"),
        reversed: o.flag("reversed"),
      })
    "rectangular" =>
      Rectangular({
        dir: o.read("dir", (at, v) => at.vec2(v)),
        dir2: o.read_some("dir2", (at, v) => at.vec2(v)),
        direction: o.some_text("direction"),
        direction2: o.some_text("direction2"),
        count: o.whole("count"),
        spacing: o.real("spacing"),
        count2: o.whole("count2"),
        spacing2: o.real("spacing2"),
        alignment: alignment("alignment"),
        alignment2: alignment("alignment2"),
        reversed: o.flag("reversed"),
        reversed2: o.flag("reversed2"),
        row: row("row"),
        row2: row("row2"),
      })
    other => self.fail("unknown variant `\{other}`")
  }
  o.done()
  kind
}

///|
fn Place::pattern(
  self : Place,
  value : Json,
) -> SketchPattern raise SketchError {
  let o = self.object(value)
  let pattern : SketchPattern = {
    id: o.text("id"),
    entities: o.strings("entities"),
    kind: o.read("kind", (at, v) => at.pattern_kind(v)),
    count_expression: o.some_text("count_expression"),
    instances: o.read("instances", (at, v) => {
      at.list(v, (at, v) => {
        let i = at.object(v)
        let instance : PatternInstance = {
          index: i.read("index", (at, v) => {
            let (a, b) = at.pair(v)
            (at.item(0).whole(a), at.item(1).whole(b))
          }),
          curves: i.strings("curves"),
          points: i.read("points", (at, v) => {
            at.list(v, (at, v) => {
              let (p, q) = at.pair(v)
              (at.item(0).text(p), at.item(1).text(q))
            })
          }),
          constraints: i.strings("constraints"),
        }
        i.done()
        instance
      })
    }),
    expressions: o.read_or("expressions", Map([]), (at, v) => {
      let e = at.object(v)
      let out = Map([])
      for key, value in e.fields {
        out[key] = at.at(key).text(value)
      }
      out
    }),
  }
  o.done()
  pattern
}

///|
fn Place::group(self : Place, value : Json) -> SketchGroup raise SketchError {
  let o = self.object(value)
  let ids = (o : In, key : String) => o.list(key, (at, v) => at.text(v))
  let group : SketchGroup = {
    id: o.text("id"),
    name: o.some_text("name"),
    curves: o.strings("curves"),
    axis: o.text("axis"),
    // What a later version may have here keeps the group's size.
    scale: if o.get("scale") is Some(String("free")) {
      Free
    } else {
      Fixed
    },
    length: o.real("length"),
    points: o.read("points", (at, v) => {
      at.list(v, (at, v) => {
        let (id, place) = at.pair(v)
        (at.item(0).text(id), at.item(1).vec2(place))
      })
    }),
    radii: o.list("radii", (at, v) => {
      let (id, r) = at.pair(v)
      (at.item(0).text(id), at.item(1).real(r))
    }),
    held: ids(o, "held"),
    loose: ids(o, "loose"),
    show_held: o.flag("show_held"),
    open: o.read_some("open", (at, v) => {
      let g = at.object(v)
      let open : GroupOpen = {
        driving: ids(g, "driving"),
        outside: ids(g, "outside"),
        points: ids(g, "points"),
        own: ids(g, "own"),
      }
      g.done()
      open
    }),
  }
  o.done()
  group
}

///|
fn Place::offset_role(
  self : Place,
  value : Json,
) -> OffsetRole raise SketchError {
  let o = self.object(value)
  let role : OffsetRole = {
    output: o.text("output"),
    kind: o.read("kind", (at, v) => {
      at.word(v, word => {
        match word {
          "line" => Some(OffsetRoleKind::Line)
          "arc" => Some(Arc)
          _ => None
        }
      })
    }),
    start: o.text("start"),
    end: o.text("end"),
    retired: o.must_flag("retired"),
    flags: o.read_or("flags", OffsetRoleFlags::none(), (at, v) => {
      let f = at.object(v)
      let flags : OffsetRoleFlags = {
        construction: f.must_flag("construction"),
        centerline: f.must_flag("centerline"),
        reversed: f.must_flag("reversed"),
        fixed: f.must_flag("fixed"),
        infinite: f.flag("infinite"),
      }
      f.only()
      flags
    }),
  }
  o.only()
  role
}

///|
fn Place::offset(self : Place, value : Json) -> OffsetChain raise SketchError {
  let o = self.object(value)
  let chain : OffsetChain = {
    sources: o.read("sources", (at, v) => at.walk(v)),
    outputs: o.strings("outputs"),
    distance: o.real("distance"),
    closed: o.must_flag("closed"),
    free_ends: o.flag("free_ends"),
    topology: o.read_some("topology", (at, v) => {
      let t = at.object(v)
      let topology : OffsetTopology = {
        version: t.read("version", (at, v) => at.byte(v)),
        id: t.text("id"),
        roles: t.read("roles", (at, v) => {
          at.list(v, (at, v) => at.offset_role(v))
        }),
      }
      t.only()
      topology
    }),
  }
  o.done()
  chain
}

///|
fn Place::freeform_offset(
  self : Place,
  value : Json,
) -> FreeformOffset raise SketchError {
  let o = self.object(value)
  let offset : FreeformOffset = {
    source: o.text("source"),
    output: o.text("output"),
    forward: o.must_flag("forward"),
    distance: o.real("distance"),
    divisions: o.whole("divisions"),
    pieces: o.whole("pieces"),
    closed: o.must_flag("closed"),
    tolerance: o.real("tolerance"),
    certificate: o.read("certificate", (at, v) => at.byte(v)),
  }
  o.only()
  offset
}

///|
fn Place::freeform_chain(
  self : Place,
  value : Json,
) -> FreeformChainOffset raise SketchError {
  let o = self.object(value)
  let offset : FreeformChainOffset = {
    sources: o.read("sources", (at, v) => at.walk(v)),
    outputs: o.strings("outputs"),
    distance: o.real("distance"),
  }
  o.only()
  offset
}

///|
/// A link: what this port does not work on is kept unread.
fn Place::link(self : Place, value : Json) -> Link raise SketchError {
  let o = self.object(value)
  guard o.must("source") is Object({ "type": String(_), .. }) else {
    return self.at("source").fail("expected an object with a type")
  }
  {
    id: o.text("id"),
    kind: o.word("kind", LinkKind::Project, word => {
      match word {
        "project" => Some(LinkKind::Project)
        "include" => Some(Include)
        "intersect" => Some(Intersect)
        "text" => Some(Text)
        _ => None
      }
    }),
    saved: value,
  }
}

///|
fn Place::wire(self : Place, value : Json) -> WireRecord raise SketchError {
  let o = self.object(value)
  o.read("pts", (at, v) => at.list(v, (at, v) => at.vec3(v))) |> ignore
  { id: o.text("id"), link: o.some_text("link"), saved: value, }
}

///|
fn Place::wire_constraint(
  self : Place,
  value : Json,
) -> WireRecord raise SketchError {
  let o = self.object(value)
  o.text("type") |> ignore
  { id: o.text("id"), link: None, saved: value, }
}

///|
/// The formulas of a curve. Those of a file from before the angles in them were
/// degrees stand by themselves, and are marked so when they are not.
fn Place::equation(
  self : Place,
  value : Json,
) -> EquationCurve raise SketchError {
  let o = self.object(value)
  match o.get("degrees") {
    Some(inner) =>
      { curve: self.at("degrees").object(inner).text("curve"), saved: value, }
    None => {
      let curve = o.text("curve")
      let fields = o.fields.copy()
      fields["radians_trig"] = Json::boolean(true)
      { curve, saved: Json::object(fields), }
    }
  }
}

///|
fn Place::view(self : Place, value : Json) -> SketchView raise SketchError {
  let o = self.object(value)
  let view : SketchView = {
    hide_profile: o.flag("hide_profile"),
    hide_points: o.flag("hide_points"),
    hide_dimensions: o.flag("hide_dimensions"),
    hide_constraints: o.flag("hide_constraints"),
    hide_projected: o.flag("hide_projected"),
    hide_construction: o.flag("hide_construction"),
    hide_control_polygons: o.flag("hide_control_polygons"),
    hide_grid: o.flag("hide_grid"),
    no_snap: o.flag("no_snap"),
    slice: o.flag("slice"),
    three_d: o.flag("three_d"),
    no_plane_chosen: o.flag("no_plane_chosen"),
    color: o.read_some("color", (at, v) => {
      guard at.list(v, (at, v) => at.byte(v).to_byte()) is [r, g, b] else {
        return at.fail("expected a list of 3")
      }
      (r, g, b)
    }),
  }
  o.done()
  view
}

///|
/// Early builds of the control polygon used the field of the tangent handles for its
/// sides too.
fn name_polygon_sides(curves : Array[Curve]) -> Unit {
  let control = Set([])
  for c in curves {
    if c.kind is Spline(control=true, ..) {
      control.insert(c.id)
    }
  }
  for c in curves {
    if c.spline_control_polygon_of is None &&
      c.spline_handle_of is Some(id) &&
      control.contains(id) {
      c.spline_control_polygon_of = Some(id)
      c.spline_handle_of = None
    }
  }
}

///|
fn Place::sketch(self : Place, value : Json) -> Sketch raise SketchError {
  let o = self.object(value)
  let sk : Sketch = {
    points: o.read("points", (at, v) => at.list(v, (at, v) => at.point(v))),
    curves: o.read("curves", (at, v) => at.list(v, (at, v) => at.curve(v))),
    constraints: o.read("constraints", (at, v) => {
      at.list(v, (at, v) => at.constraint(v))
    }),
    patterns: o.list("patterns", (at, v) => at.pattern(v)),
    groups: o.list("groups", (at, v) => at.group(v)),
    links: o.list("links", (at, v) => at.link(v)),
    offsets: o.list("offsets", (at, v) => at.offset(v)),
    freeform_offsets: o.list("freeform_offsets", (at, v) => {
      at.freeform_offset(v)
    }),
    freeform_chain_offsets: o.list("freeform_chain_offsets", (at, v) => {
      at.freeform_chain(v)
    }),
    wires: o.list("wires", (at, v) => at.wire(v)),
    wire_constraints: o.list("wire_constraints", (at, v) => {
      at.wire_constraint(v)
    }),
    wires_joined: o.flag("wires_joined"),
    equations: o.list("equations", (at, v) => at.equation(v)),
    counters: o.read_or("counters", Map([]), (at, v) => {
      let c = at.object(v)
      let out = Map([])
      for key, value in c.fields {
        out[key] = at.at(key).unsigned(value, 0xffffffffffffffffUL)
      }
      out
    }),
    view: o.read_or("view", SketchView::default(), (at, v) => at.view(v)),
  }
  o.done()
  name_polygon_sides(sk.curves)
  sk
}

///|
/// The sketch `value` has, checked for nothing but its form: whatever else a design
/// goes through as it opens is `Sketch::open`'s. Give `@json.parse`
/// `preserve_number_repr=true`, or it cannot tell `1.0`, which is no index, from `1`.
pub fn Sketch::from_json(value : Json) -> Sketch raise SketchError {
  let place : Place = { path: "", unknown: [], strict: false, }
  place.sketch(value)
}
