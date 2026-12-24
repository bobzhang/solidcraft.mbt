// Ported from crates/doc/src/frame.rs: the profile library structural members are made of. A
// profile is a closed cross-section, an outline and its holes, built in code from a few dimensions;
// a dimension left out takes a default worked out from the others. Coordinates are millimetres in
// the profile's own plane, x across and y up, with the centre of the profile's bounding box at the
// origin. The outline runs counter-clockwise and holes clockwise. `member_axes` with world up is
// crates/feature-frames/src/sweep_member.rs's.
//
// Left out: the lists for dialogs (labels, examples), the records a design holds (`ProfileSpec`,
// `MemberProfile`, groups and pairs are read in build/).

///|
/// Most members one frame member feature makes.
pub const MAX_MEMBERS : Int32 = 1000

///|
/// The largest profile dimension (mm).
pub const MAX_PROFILE_SIZE : Double = 10000.0

///|
/// Is `v` a finite length within `MAX_PROFILE_SIZE` either way?
pub fn within_profile_size(v : Double) -> Bool {
  @values.is_finite(v) && v.abs() <= MAX_PROFILE_SIZE
}

///|
/// The smallest profile dimension (mm): walls and sides thinner than this are refused, and so are
/// radii smaller than this but not 0.
const MIN_PROFILE_DIMENSION : Double = 0.01

///|
/// How far from vertical (radians) a member's line may lean and still count as vertical.
const VERTICAL_TOLERANCE : Double = 1.0e-6

///|
/// The steepest flange slope a channel may have, degrees.
const MAX_FLANGE_SLOPE : Double = 20.0

///|
/// A built-in profile and its dimensions (mm; a slope in degrees). Optional dimensions take a
/// default worked out from the profile's size.
#derive(Eq, @debug.Debug)
pub(all) enum Profile {
  /// A solid rectangle, its corners optionally rounded.
  Bar(width~ : Double, height~ : Double, corner_radius~ : Double?)
  /// A solid circle.
  RoundBar(diameter~ : Double)
  /// A rectangular or square hollow section. The outer corner radius defaults to twice the wall,
  /// the inner radius to the outer one less the wall.
  RectTube(
    width~ : Double,
    height~ : Double,
    wall~ : Double,
    outer_radius~ : Double?,
    inner_radius~ : Double?,
  )
  /// A round hollow section.
  RoundTube(diameter~ : Double, wall~ : Double)
  /// An L angle: one leg `width` along x, the other `height` along y, the heel at the bottom left.
  Angle(
    width~ : Double,
    height~ : Double,
    thickness~ : Double,
    root_radius~ : Double?,
    toe_radius~ : Double?,
  )
  /// A channel open towards +x: the web along the left side, flanges `width` long. `flange` is the
  /// thickness at the middle of a flange's inside length when `flange_slope` tapers it.
  Channel(
    height~ : Double,
    width~ : Double,
    web~ : Double,
    flange~ : Double,
    root_radius~ : Double?,
    toe_radius~ : Double?,
    flange_slope~ : Double?,
  )
  /// An I or H beam with parallel flanges.
  IBeam(
    height~ : Double,
    width~ : Double,
    web~ : Double,
    flange~ : Double,
    root_radius~ : Double?,
  )
}

///|
/// The dimensions a kind of profile needs, and those that default when left out; none for a kind
/// that isn't one.
pub fn profile_dimensions(kind : String) -> (Array[String], Array[String])? {
  match kind {
    "bar" => Some((["width", "height"], ["corner_radius"]))
    "round_bar" => Some((["diameter"], []))
    "rect_tube" =>
      Some((["width", "height", "wall"], ["outer_radius", "inner_radius"]))
    "round_tube" => Some((["diameter", "wall"], []))
    "angle" =>
      Some((["width", "height", "thickness"], ["root_radius", "toe_radius"]))
    "channel" =>
      Some(
        (
          ["height", "width", "web", "flange"],
          ["root_radius", "toe_radius", "flange_slope"],
        ),
      )
    "i_beam" => Some((["height", "width", "web", "flange"], ["root_radius"]))
    _ => None
  }
}

///|
/// The profile of `kind` with the dimensions `dims` (mm; a slope in degrees).
pub fn Profile::of(
  kind : String,
  dims : Map[String, Double],
) -> Profile raise FrameError {
  guard profile_dimensions(kind) is Some((required, optional)) else {
    raise Invalid(
      "unknown profile kind `\{kind}` (bar, round_bar, rect_tube, round_tube, angle, channel or i_beam)",
    )
  }
  for name, _ in dims {
    if !required.contains(name) && !optional.contains(name) {
      raise Invalid("a \{kind} profile has no dimension `\{name}`")
    }
  }
  for name in required {
    if !dims.contains(name) {
      raise Invalid("a \{kind} profile needs `\{name}`")
    }
  }
  let d = (name : String) => dims.get(name).unwrap_or(0.0)
  let o = (name : String) => dims.get(name)
  match kind {
    "bar" =>
      Bar(
        width=d("width"),
        height=d("height"),
        corner_radius=o("corner_radius"),
      )
    "round_bar" => RoundBar(diameter=d("diameter"))
    "rect_tube" =>
      RectTube(
        width=d("width"),
        height=d("height"),
        wall=d("wall"),
        outer_radius=o("outer_radius"),
        inner_radius=o("inner_radius"),
      )
    "round_tube" => RoundTube(diameter=d("diameter"), wall=d("wall"))
    "angle" =>
      Angle(
        width=d("width"),
        height=d("height"),
        thickness=d("thickness"),
        root_radius=o("root_radius"),
        toe_radius=o("toe_radius"),
      )
    "channel" =>
      Channel(
        height=d("height"),
        width=d("width"),
        web=d("web"),
        flange=d("flange"),
        root_radius=o("root_radius"),
        toe_radius=o("toe_radius"),
        flange_slope=o("flange_slope"),
      )
    _ =>
      IBeam(
        height=d("height"),
        width=d("width"),
        web=d("web"),
        flange=d("flange"),
        root_radius=o("root_radius"),
      )
  }
}

///|
/// `v` as a dimension: finite, within the smallest and the largest.
fn dim(name : String, v : Double) -> Double raise FrameError {
  if v >= MIN_PROFILE_DIMENSION && v <= MAX_PROFILE_SIZE {
    v
  } else {
    raise Invalid(
      "profile `\{name}` must be between 0.01 and 10000 mm (got \{plain(v)})",
    )
  }
}

///|
/// `v` as a radius: 0 (a sharp corner), or a dimension.
fn radius(name : String, v : Double) -> Double raise FrameError {
  if v == 0.0 || (v >= MIN_PROFILE_DIMENSION && v <= MAX_PROFILE_SIZE) {
    v
  } else {
    raise Invalid(
      "profile `\{name}` must be 0 or between 0.01 and 10000 mm (got \{plain(v)})",
    )
  }
}

///|
fn less(
  a_name : String,
  a : Double,
  b_name : String,
  b : Double,
) -> Unit raise FrameError {
  if !(a < b) {
    raise Invalid(
      "profile `\{a_name}` (\{plain(a)}) must be less than \{b_name} (\{plain(b)})",
    )
  }
}

///|
fn less_half(
  a_name : String,
  a : Double,
  b_name : String,
  b : Double,
) -> Unit raise FrameError {
  if !(2.0 * a < b) {
    raise Invalid(
      "profile `\{a_name}` (\{plain(a)}) must be less than half \{b_name} (\{plain(b / 2.0)})",
    )
  }
}

///|
/// Radius `r` at most `room` (with a little slack for rounding).
fn at_most(
  what : String,
  r : Double,
  room : Double,
  why : String,
) -> Unit raise FrameError {
  if !(r <= room + 1.0e-9 * (1.0 + room.abs())) {
    raise Invalid(
      "profile \{what} (\{plain(r)}) must be at most \{plain(fmax(room, 0.0))} mm: \{why}",
    )
  }
}

///|
/// A number to four decimals, as Rust's `{:.4}` writes it.
fn four_decimals(x : Double) -> String {
  if !@values.is_finite(x) || x.abs() > 1.0e11 {
    return plain(x)
  }
  // Rust rounds the exact value: a tie of the scaled one is decided by what scaling lost.
  let scaled = x.abs() * 10000.0
  let below = scaled.floor()
  let part = scaled - below
  let lost = @det.fma(x.abs(), 10000.0, -scaled)
  let up = part > 0.5 ||
    (part == 0.5 && (lost > 0.0 || (lost == 0.0 && below % 2.0 != 0.0)))
  let n = (if up { below + 1.0 } else { below }).to_int64()
  let whole = n / 10000L
  let rest = (n % 10000L).to_string()
  let sign = if x < 0.0 { "-" } else { "" }
  "\{sign}\{whole}.\{"0".repeat(4 - rest.length())}\{rest}"
}

///|
/// A number for a name: up to four decimals, without trailing zeros.
pub fn short(x : Double) -> String {
  let t = four_decimals(x)
  let t = if t.contains(".") {
    t.trim_end(chars="0").trim_end(chars=".").to_owned()
  } else {
    t
  }
  if t == "-0" {
    "0"
  } else {
    t
  }
}

///|
fn by_x(v : Array[Double]) -> String {
  v.map(short).join("x")
}

///|
/// A short description from the kind and its main sizes, such as `Rect Tube 40x40x3`: what a member
/// body is named after.
pub fn Profile::description(self : Profile) -> String {
  match self {
    Bar(width~, height~, ..) => "Bar \{by_x([width, height])}"
    RoundBar(diameter~) => "Round Bar \{short(diameter)}"
    RectTube(width~, height~, wall~, ..) =>
      "Rect Tube \{by_x([width, height, wall])}"
    RoundTube(diameter~, wall~) => "Round Tube \{by_x([diameter, wall])}"
    Angle(width~, height~, thickness~, ..) =>
      "Angle \{by_x([width, height, thickness])}"
    Channel(height~, width~, web~, ..) =>
      "Channel \{by_x([height, width, web])}"
    IBeam(height~, width~, web~, ..) => "I-Beam \{by_x([height, width, web])}"
  }
}

///|
fn room(x : Double) -> Double {
  if @values.is_finite(x) {
    fmax(x, 0.0)
  } else {
    0.0
  }
}

///|
/// A default radius made smaller than the smallest radius is a sharp corner, so the filled profile
/// passes the checks the original did.
fn sharp(r : Double) -> Double {
  if r < MIN_PROFILE_DIMENSION {
    0.0
  } else {
    r
  }
}

///|
/// The profile with every defaulted dimension written out. A default radius is made smaller where
/// the profile leaves less room for it than its usual size.
pub fn Profile::filled(self : Profile) -> Profile {
  match self {
    Bar(width~, height~, corner_radius~) =>
      Bar(width~, height~, corner_radius=Some(corner_radius.unwrap_or(0.0)))
    RectTube(width~, height~, wall~, outer_radius~, inner_radius~) => {
      let r = match outer_radius {
        Some(r) => r
        None => fmin(2.0 * wall, fmin(width, height) / 2.0)
      }
      // The default is the outer radius less the wall.
      let ri = match inner_radius {
        Some(r) => r
        None => sharp(room(r - wall))
      }
      RectTube(
        width~,
        height~,
        wall~,
        outer_radius=Some(r),
        inner_radius=Some(ri),
      )
    }
    Angle(width~, height~, thickness=t, root_radius~, toe_radius~) => {
      // Root and toe share the inside length of the shorter leg.
      let leg = room(fmin(width, height) - t)
      let (r1, r2) = match (root_radius, toe_radius) {
        (Some(r1), Some(r2)) => (r1, r2)
        (Some(r1), None) => (r1, sharp(fmin(t / 2.0, room(leg - r1))))
        (None, Some(r2)) => (sharp(fmin(t, room(leg - r2))), r2)
        (None, None) => {
          let k = if 1.5 * t > leg { leg / (1.5 * t) } else { 1.0 }
          (sharp(t * k), sharp(t / 2.0 * k))
        }
      }
      Angle(
        width~,
        height~,
        thickness=t,
        root_radius=Some(r1),
        toe_radius=Some(r2),
      )
    }
    Channel(
      height~,
      width~,
      web~,
      flange~,
      root_radius~,
      toe_radius~,
      flange_slope~,
    ) => {
      let r2 = toe_radius.unwrap_or(0.0)
      let slope = flange_slope.unwrap_or(0.0)
      let (_, at_web) = tapered_flange_ends(width - web, flange, slope)
      // The root shares a flange's inside length with the toe, and the web's inside height with the
      // other root.
      let r1 = match root_radius {
        Some(r) => r
        None =>
          sharp(
            fmin(
              fmin(web, room(width - web - r2)),
              room(height - 2.0 * at_web) / 2.0,
            ),
          )
      }
      Channel(
        height~,
        width~,
        web~,
        flange~,
        root_radius=Some(r1),
        toe_radius=Some(r2),
        flange_slope=Some(slope),
      )
    }
    IBeam(height~, width~, web~, flange~, root_radius~) => {
      let r = match root_radius {
        Some(r) => r
        None =>
          sharp(
            fmin(
              fmin(web, room(width - web) / 2.0),
              room(height - 2.0 * flange) / 2.0,
            ),
          )
      }
      IBeam(height~, width~, web~, flange~, root_radius=Some(r))
    }
    RoundBar(..) | RoundTube(..) => self
  }
}

///|
/// The profile's own origin, in the bounding-box-centred coordinates `region` uses: the point its
/// dimensions are measured from (a bar's or an angle's bottom-left corner; the middle of a channel's
/// web back; the centre of a round bar, a tube or an I beam).
pub fn Profile::origin(self : Profile) -> @values.Vec2 {
  match self {
    Bar(width~, height~, ..) | Angle(width~, height~, ..) =>
      v2(-width / 2.0, -height / 2.0)
    RoundBar(..) | RoundTube(..) | RectTube(..) | IBeam(..) => zero2
    Channel(width~, ..) => v2(-width / 2.0, 0.0)
  }
}

///|
/// The profile's cross-section, the bounding box centred on the origin. An error names the dimension
/// that is out of range or does not fit.
pub fn Profile::region(self : Profile) -> @values.Region2 raise FrameError {
  match self.filled() {
    Bar(width~, height~, corner_radius~) => {
      let w = dim("width", width)
      let h = dim("height", height)
      let r = radius("corner_radius", corner_radius.unwrap_or(0.0))
      if r > fmin(w, h) / 2.0 {
        raise Invalid(
          "profile `corner_radius` (\{plain(r)}) must be at most half the smaller side (\{plain(fmin(w, h) / 2.0)})",
        )
      }
      { outer: rounded_rect(w, h, r), holes: [], }
    }
    RoundBar(diameter~) =>
      {
        outer: @values.Loop2::circle(zero2, dim("diameter", diameter) / 2.0),
        holes: [],
      }
    RectTube(width~, height~, wall~, outer_radius~, inner_radius~) => {
      let w = dim("width", width)
      let h = dim("height", height)
      let t = dim("wall", wall)
      less_half("wall", t, "the smaller side", fmin(w, h))
      let ro = radius("outer_radius", outer_radius.unwrap_or(0.0))
      if ro > fmin(w, h) / 2.0 {
        raise Invalid(
          "profile `outer_radius` (\{plain(ro)}) must be at most half the smaller side (\{plain(fmin(w, h) / 2.0)})",
        )
      }
      let ri = radius("inner_radius", inner_radius.unwrap_or(0.0))
      let inside = fmin(w - 2.0 * t, h - 2.0 * t)
      if ri > inside / 2.0 {
        raise Invalid(
          "profile `inner_radius` (\{plain(ri)}) must be at most half the inside's smaller side (\{plain(inside / 2.0)})",
        )
      }
      // The hole must stay inside the outline: with `d` past 0 the two corner arcs come closest on
      // the diagonal, `ro - ri - d√2` apart, which must be at least the smallest dimension.
      let d = ro - t - ri
      let apart = ro - ri - MIN_PROFILE_DIMENSION
      if d > 0.0 && (apart < 0.0 || apart * apart < 2.0 * d * d) {
        raise Invalid(
          "profile `inner_radius` (\{plain(ri)}) is too small for `outer_radius` (\{plain(ro)}) and `wall` (\{plain(t)}): the hole's corners come through the outer corners; an inner radius of at least the outer one less the wall always fits",
        )
      }
      {
        outer: rounded_rect(w, h, ro),
        holes: [rounded_rect(w - 2.0 * t, h - 2.0 * t, ri).reversed()],
      }
    }
    RoundTube(diameter~, wall~) => {
      let d = dim("diameter", diameter)
      let t = dim("wall", wall)
      less_half("wall", t, "the diameter", d)
      {
        outer: @values.Loop2::circle(zero2, d / 2.0),
        holes: [@values.Loop2::circle(zero2, d / 2.0 - t).reversed()],
      }
    }
    Angle(width~, height~, thickness~, root_radius~, toe_radius~) => {
      let a = dim("width", width)
      let b = dim("height", height)
      let t = dim("thickness", thickness)
      less("thickness", t, "the shorter leg", fmin(a, b))
      let r1 = radius("root_radius", root_radius.unwrap_or(0.0))
      let r2 = radius("toe_radius", toe_radius.unwrap_or(0.0))
      at_most("`toe_radius`", r2, t, "the thickness")
      at_most(
        "`root_radius` + `toe_radius`",
        r1 + r2,
        fmin(a, b) - t,
        "the inside length of the shorter leg",
      )
      let pts = [(0.0, 0.0), (a, 0.0), (a, t), (t, t), (t, b), (0.0, b)]
      {
        outer: rounded_polygon(shifted(pts, a, b), [0.0, 0.0, r2, r1, r2, 0.0]),
        holes: [],
      }
    }
    Channel(
      height~,
      width~,
      web~,
      flange~,
      root_radius~,
      toe_radius~,
      flange_slope~,
    ) => {
      let h = dim("height", height)
      let b = dim("width", width)
      let tw = dim("web", web)
      let tf = dim("flange", flange)
      less("web", tw, "width", b)
      let slope = flange_slope.unwrap_or(0.0)
      if !(slope >= 0.0 && slope <= MAX_FLANGE_SLOPE) {
        raise Invalid(
          "profile `flange_slope` must be between 0 and 20 degrees (got \{plain(slope)})",
        )
      }
      // Each flange's thickness at its toe and at the web: `tf` both, without a slope.
      let (at_toe, at_web) = tapered_flange_ends(b - tw, tf, slope)
      if slope == 0.0 {
        less_half("flange", tf, "the height", h)
      } else {
        if at_toe < MIN_PROFILE_DIMENSION {
          raise Invalid(
            "profile `flange_slope` (\{plain(slope)}°) leaves a flange \{four_decimals(at_toe)} mm thick at its toe; it must be at least 0.01 mm",
          )
        }
        if 2.0 * at_web >= h {
          raise Invalid(
            "profile flanges at the web (\{four_decimals(at_web)} mm thick) must be less than half the height (\{plain(h / 2.0)})",
          )
        }
      }
      let r1 = radius("root_radius", root_radius.unwrap_or(0.0))
      let r2 = radius("toe_radius", toe_radius.unwrap_or(0.0))
      at_most("`toe_radius`", r2, at_toe, "the flange thickness at the toe")
      at_most(
        "`root_radius` + `toe_radius`",
        r1 + r2,
        b - tw,
        "the inside length of a flange",
      )
      at_most(
        "`root_radius`",
        r1,
        (h - 2.0 * at_web) / 2.0,
        "half the web's inside height",
      )
      let pts = [
        (0.0, 0.0),
        (b, 0.0),
        (b, at_toe),
        (tw, at_web),
        (tw, h - at_web),
        (b, h - at_toe),
        (b, h),
        (0.0, h),
      ]
      {
        outer: rounded_polygon(shifted(pts, b, h), [
          0.0, 0.0, r2, r1, r1, r2, 0.0, 0.0,
        ]),
        holes: [],
      }
    }
    IBeam(height~, width~, web~, flange~, root_radius~) => {
      let h = dim("height", height)
      let b = dim("width", width)
      let tw = dim("web", web)
      let tf = dim("flange", flange)
      less("web", tw, "width", b)
      less_half("flange", tf, "the height", h)
      let r = radius("root_radius", root_radius.unwrap_or(0.0))
      at_most(
        "`root_radius`",
        r,
        (b - tw) / 2.0,
        "the inside length of a flange",
      )
      at_most(
        "`root_radius`",
        r,
        (h - 2.0 * tf) / 2.0,
        "half the web's inside height",
      )
      let x = b / 2.0
      let y = h / 2.0
      let w = tw / 2.0
      let f = h / 2.0 - tf
      let pts = [
        v2(-x, -y),
        v2(x, -y),
        v2(x, -f),
        v2(w, -f),
        v2(w, f),
        v2(x, f),
        v2(x, y),
        v2(-x, y),
        v2(-x, f),
        v2(-w, f),
        v2(-w, -f),
        v2(-x, -f),
      ]
      let radii = [0.0, 0.0, 0.0, r, r, 0.0, 0.0, 0.0, 0.0, r, r, 0.0]
      { outer: rounded_polygon(pts, radii), holes: [], }
    }
  }
}

///|
/// Points given with the heel at the origin, moved so a `w` × `h` bounding box is centred on it.
fn shifted(
  pts : Array[(Double, Double)],
  w : Double,
  h : Double,
) -> Array[@values.Vec2] {
  pts.map(p => v2(p.0 - w / 2.0, p.1 - h / 2.0))
}

///|
fn rounded_rect(
  w : Double,
  h : Double,
  r : Double,
) -> @values.Loop2 raise FrameError {
  let x = w / 2.0
  let y = h / 2.0
  rounded_polygon([v2(-x, -y), v2(x, -y), v2(x, y), v2(-x, y)], [r, r, r, r])
}

///|
/// The counter-clockwise polygon `pts` with each corner rounded by its radius in `radii` (0: a sharp
/// corner). Convex and concave corners alike: the arc is tangent to both edges. An error when the
/// arcs at the two ends of an edge need more than its length.
pub fn rounded_polygon(
  pts : Array[@values.Vec2],
  radii : Array[Double],
) -> @values.Loop2 raise FrameError {
  let n = pts.length()
  if n < 3 || radii.length() != n {
    raise Invalid(
      "a profile polygon needs 3 or more corners, each with a radius",
    )
  }
  // Each corner as (where its arc starts, where it ends, the arc).
  let corners : Array[(@values.Vec2, @values.Vec2, @values.Seg2?)] = []
  for i in 0..<n {
    let prev = pts[(i + n - 1) % n]
    let v = pts[i]
    let next = pts[(i + 1) % n]
    let r = radii[i]
    guard (v - prev).normalized2() is Some(d1) &&
      (next - v).normalized2() is Some(d2) else {
      raise Invalid("a profile polygon has two corners in one place")
    }
    let turn = @det.atan2(d1.cross2(d2), d1.dot2(d2))
    if r <= 0.0 || turn.abs() < 1.0e-12 {
      corners.push((v, v, None))
      continue
    }
    if turn.abs() > PI - 1.0e-9 {
      raise Invalid("a profile polygon turns back on itself")
    }
    let l = r * @det.tan(turn.abs() / 2.0)
    let t1 = v - d1.scale(l)
    let t2 = v + d2.scale(l)
    let side = if turn > 0.0 { d1.perp() } else { d1.perp().scale(-1.0) }
    let center = t1 + side.scale(r)
    let start = (t1 - center).angle()
    corners.push((t1, t2, Some(Arc(center~, radius=r, start~, sweep=turn))))
  }
  let segs = []
  for i in 0..<n {
    let (_, out, arc) = corners[i]
    let (inn, _, _) = corners[(i + 1) % n]
    let a = pts[i]
    let b = pts[(i + 1) % n]
    if arc is Some(arc) {
      segs.push(arc)
    }
    // The edge left between the two arcs must run the edge's way (or be empty).
    let along = (inn - out).dot2(b - a)
    if along < -1.0e-9 * (1.0 + a.dist2(b)) {
      raise Invalid(
        "profile corner radii do not fit along an edge \{four_decimals(a.dist2(b))} mm long",
      )
    }
    if out.dist2(inn) > 1.0e-9 {
      segs.push(@values.Seg2::Line(a=out, b=inn))
    }
  }
  { segs, }
}

///|
/// A tapered flange's thickness at its two ends: (at the toe, at the root).
fn tapered_flange_ends(
  inside : Double,
  thickness : Double,
  slope : Double,
) -> (Double, Double) {
  let change = inside / 2.0 * @det.tan(to_radians(slope))
  (thickness - change, thickness + change)
}

///|
/// A profile's section properties (mm², mm, mm⁴). Second moments are about axes through the
/// centroid, parallel to the profile's x and y.
#derive(Eq, @debug.Debug)
pub(all) struct Section {
  area : Double
  centroid : @values.Vec2
  /// ∫ y² dA about the centroid: bending about the x axis.
  ixx : Double
  /// ∫ x² dA about the centroid: bending about the y axis.
  iyy : Double
  ixy : Double
  /// The bounding box's size.
  width : Double
  height : Double
}

///|
/// Gauss–Legendre nodes and weights on [0, 1] (5 points).
let gl5 : Array[(Double, Double)] = [
  (0.046910077030668, 0.1184634425280945),
  (0.2307653449471585, 0.2393143352496832),
  (0.5, 0.2844444444444444),
  (0.7692346550528415, 0.2393143352496832),
  (0.953089922969332, 0.1184634425280945),
]

///|
/// The boundary integrals of one loop, as it runs (counter-clockwise positive): area, ∫x dA, ∫y dA,
/// ∫x² dA, ∫y² dA, ∫xy dA, by Green's theorem.
fn loop_moments(l : @values.Loop2) -> Array[Double] {
  let m = Array::make(6, 0.0)
  for seg in l.segs {
    let pieces = if seg is Line(..) { 1 } else { 16 }
    let h = 1.0 / pieces.to_double()
    for k in 0..<pieces {
      for node in gl5 {
        let t = (k.to_double() + node.0) * h
        let p = seg.point_at(t)
        let dp = seg.derivative(t)
        let w = node.1 * h
        m[0] += w * (p.x * dp.y)
        m[1] += w * (0.5 * p.x * p.x * dp.y)
        m[2] += w * (-0.5 * p.y * p.y * dp.x)
        m[3] += w * (p.x * p.x * p.x * dp.y / 3.0)
        m[4] += w * (-p.y * p.y * p.y * dp.x / 3.0)
        m[5] += w * (0.5 * p.x * p.x * p.y * dp.y)
      }
    }
  }
  m
}

///|
/// Points of `l` that include its extremes along x and y: every segment's ends, and where an arc
/// passes a quarter turn. Free-form segments add the polyline points within 1 µm.
fn extreme_points(l : @values.Loop2) -> Array[@values.Vec2] {
  let out = []
  for seg in l.segs {
    match seg {
      Line(a~, b~) => {
        out.push(a)
        out.push(b)
      }
      Arc(center~, radius~, start~, sweep~) => {
        out.push(seg.start())
        out.push(seg.end())
        let (lo, hi) = if sweep >= 0.0 {
          (start, start + sweep)
        } else {
          (start + sweep, start)
        }
        let mut k = (lo / HALF_PI).ceil()
        // An arc turns at most once around: five quarter turns at most.
        for _ in 0..<5 {
          let t = k * HALF_PI
          if t > hi {
            break
          }
          out.push(center + @geom.from_angle(t).scale(radius))
          k += 1.0
        }
      }
      _ => out.append(seg.polyline(0.001))
    }
  }
  out
}

///|
/// The section properties of `region` (outer loop and holes, whichever way each runs).
pub fn section(region : @values.Region2) -> Section {
  let m = loop_moments(region.outer.ccw())
  for hole in region.holes {
    let h = loop_moments(hole.ccw())
    for i in 0..<6 {
      m[i] -= h[i]
    }
  }
  let a = m[0]
  let (cx, cy) = if a.abs() > 1.0e-300 {
    (m[1] / a, m[2] / a)
  } else {
    (0.0, 0.0)
  }
  let (width, height) = match
    profile_bounds([{ outer: region.outer, holes: [], }]) {
    Some((lo, hi)) => (hi.x - lo.x, hi.y - lo.y)
    None => (0.0, 0.0)
  }
  {
    area: a,
    centroid: v2(cx, cy),
    ixx: m[4] - a * cy * cy,
    iyy: m[3] - a * cx * cx,
    ixy: m[5] - a * cx * cy,
    width,
    height,
  }
}

///|
/// The point of a profile that sits on a member's line.
#derive(Eq, @debug.Debug)
pub(all) enum Anchor {
  /// The profile's drawn origin.
  Origin
  Center
  Centroid
  TopLeft
  Top
  TopRight
  Left
  Right
  BottomLeft
  Bottom
  BottomRight
}

///|
/// The anchor a design names so.
pub fn Anchor::named(name : String) -> Anchor? {
  match name {
    "origin" => Some(Origin)
    "center" => Some(Center)
    "centroid" => Some(Centroid)
    "top_left" => Some(TopLeft)
    "top" => Some(Top)
    "top_right" => Some(TopRight)
    "left" => Some(Left)
    "right" => Some(Right)
    "bottom_left" => Some(BottomLeft)
    "bottom" => Some(Bottom)
    "bottom_right" => Some(BottomRight)
    _ => None
  }
}

///|
/// Where `anchor` is on the profile made of `regions`, in the profile's own coordinates.
pub fn anchor_point(
  regions : Array[@values.Region2],
  anchor : Anchor,
) -> @values.Vec2 {
  guard profile_bounds(regions) is Some((lo, hi)) else { return zero2 }
  let mid = v2((lo.x + hi.x) / 2.0, (lo.y + hi.y) / 2.0)
  match anchor {
    Origin => zero2
    Center => mid
    Centroid => {
      let mut a = 0.0
      let mut c = zero2
      for r in regions {
        let s = section(r)
        a += s.area
        c = c + s.centroid.scale(s.area)
      }
      if a > 1.0e-300 {
        c.over(a)
      } else {
        mid
      }
    }
    TopLeft => v2(lo.x, hi.y)
    Top => v2(mid.x, hi.y)
    TopRight => hi
    Left => v2(lo.x, mid.y)
    Right => v2(hi.x, mid.y)
    BottomLeft => lo
    Bottom => v2(mid.x, lo.y)
    BottomRight => v2(hi.x, lo.y)
  }
}

///|
/// `l` with its points mapped by `m` and its arcs' angles by `turn` (start, sweep).
fn map_loop(
  l : @values.Loop2,
  m : (@values.Vec2) -> @values.Vec2,
  turn : (Double, Double) -> (Double, Double),
) -> @values.Loop2 {
  {
    segs: l.segs.map(g => {
      match g {
        Line(a~, b~) => @values.Seg2::Line(a=m(a), b=m(b))
        Arc(center~, radius~, start~, sweep~) => {
          let (start, sweep) = turn(start, sweep)
          Arc(center=m(center), radius~, start~, sweep~)
        }
        Cubic(p0~, p1~, p2~, p3~) =>
          Cubic(p0=m(p0), p1=m(p1), p2=m(p2), p3=m(p3))
        Conic(a~, apex~, b~, w~) => Conic(a=m(a), apex=m(apex), b=m(b), w~)
        Bezier(p) => Bezier(p.map(m))
      }
    }),
  }
}

///|
/// `region` mirrored across its y axis (x → −x), its loops still running the way a region expects.
pub fn mirrored(region : @values.Region2) -> @values.Region2 {
  let lp = (l : @values.Loop2) => {
    map_loop(l, p => v2(-p.x, p.y), (start, sweep) => (PI - start, -sweep)).reversed()
  }
  { outer: lp(region.outer), holes: region.holes.map(lp), }
}

///|
/// `region` turned by `angle` (radians, counter-clockwise) about its `anchor` point and moved so
/// that point lands on `at`.
pub fn placed(
  region : @values.Region2,
  anchor : @values.Vec2,
  at : @values.Vec2,
  angle : Double,
) -> @values.Region2 {
  let c = @det.cos(angle)
  let s = @det.sin(angle)
  let map = (p : @values.Vec2) => {
    let q = p - anchor
    at + v2(c * q.x - s * q.y, s * q.x + c * q.y)
  }
  let lp = (l : @values.Loop2) => {
    map_loop(l, map, (start, sweep) => (start + angle, sweep))
  }
  { outer: lp(region.outer), holes: region.holes.map(lp), }
}

///|
/// `region` with each full circle (a loop of one whole-turn arc) starting at angle `start`, turning
/// the way it did. From crates/doc/src/eval_frame.rs.
pub fn seamed(region : @values.Region2, start : Double) -> @values.Region2 {
  let seam = (l : @values.Loop2) => {
    let one : @values.Loop2 = match l.segs {
      [Arc(center~, radius~, sweep~, ..)] if (sweep.abs() - TAU).abs() < 1.0e-9 => {
        let seg = @values.Seg2::Arc(center~, radius~, start~, sweep~)
        { segs: [seg], }
      }
      _ => l
    }
    one
  }
  { outer: seam(region.outer), holes: region.holes.map(seam), }
}

///|
/// The world direction a frame member's profile takes as up: world +Z by default. Lines along it are
/// the vertical members.
#derive(Eq, @debug.Debug)
pub(all) enum UpAxis {
  X
  NegX
  Y
  NegY
  Z
  NegZ
}

///|
/// The up axis a design names so.
pub fn UpAxis::named(name : String) -> UpAxis? {
  match name {
    "X" => Some(X)
    "-X" => Some(NegX)
    "Y" => Some(Y)
    "-Y" => Some(NegY)
    "Z" => Some(Z)
    "-Z" => Some(NegZ)
    _ => None
  }
}

///|
/// The up direction, a world unit vector.
pub fn UpAxis::up(self : UpAxis) -> @values.Vec3 {
  match self {
    X => axis_x
    NegX => -axis_x
    Y => axis_y
    NegY => -axis_y
    Z => axis_z
    NegZ => -axis_z
  }
}

///|
/// The world direction a vertical member's profile x takes: world +X, or world +Y when X is up.
pub fn UpAxis::across(self : UpAxis) -> @values.Vec3 {
  match self {
    X | NegX => axis_y
    _ => axis_x
  }
}

///|
/// The directions a member's profile x and y take for a member running along `d` with world +Z up.
fn axes_with_z_up(
  d : @values.Vec3,
  angle : Double,
) -> (@values.Vec3, @values.Vec3)? {
  guard @values.is_finite(angle) && d.normalized() is Some(d) else {
    return None
  }
  let up = axis_z - d.scale(axis_z.dot(d))
  let (x, y) = match up.normalized() {
    Some(y) if up.len() > VERTICAL_TOLERANCE => (y.cross(d), y)
    _ => (axis_x, d.cross(axis_x))
  }
  Some(turned(x, y, angle))
}

///|
fn turned(
  x : @values.Vec3,
  y : @values.Vec3,
  angle : Double,
) -> (@values.Vec3, @values.Vec3) {
  let c = @det.cos(angle)
  let s = @det.sin(angle)
  (x.scale(c) + y.scale(s), y.scale(c) - x.scale(s))
}

///|
/// The directions a member's profile x and y take in the world, for a member running along `d` (any
/// length): the profile's y points up as far as the line allows and x = y × d, so x × y runs along
/// the line; a vertical member's x is `UpAxis::across`. `angle` (radians) then turns the profile
/// counter-clockwise about the line, seen looking back from its end. None for a direction of no
/// length.
pub fn member_axes(
  d : @values.Vec3,
  angle : Double,
  up : UpAxis,
) -> (@values.Vec3, @values.Vec3)? {
  if up == Z {
    return axes_with_z_up(d, angle)
  }
  let z = up.up()
  let x = up.across()
  let y = z.cross(x)
  let world = (v : @values.Vec3) => x.scale(v.x) + y.scale(v.y) + z.scale(v.z)
  axes_with_z_up(v3(d.dot(x), d.dot(y), d.dot(z)), angle).map(a => {
    (world(a.0), world(a.1))
  })
}

///|
/// `member_axes` for a member running along `dir` with its `up` given (Auto's lined-up sections): the
/// profile's y is `up` made square to `dir` and x = y × dir; `turn` (radians) then turns the profile.
/// None when either has no length or `up` runs along `dir`.
pub fn group_axes(
  dir : @values.Vec3,
  up : @values.Vec3,
  turn : Double,
) -> (@values.Vec3, @values.Vec3)? {
  guard dir.normalized() is Some(d) && up.normalized() is Some(up) else {
    return None
  }
  let y = up - d.scale(up.dot(d))
  guard y.len() > VERTICAL_TOLERANCE && y.normalized() is Some(y) else {
    return None
  }
  Some(turned(y.cross(d), y, turn))
}

///|
/// The bounding box (lowest and highest corner) of a profile's regions; none without any.
pub fn profile_bounds(
  regions : Array[@values.Region2],
) -> (@values.Vec2, @values.Vec2)? {
  let mut lo = v2(@double.infinity, @double.infinity)
  let mut hi = v2(@double.neg_infinity, @double.neg_infinity)
  for r in regions {
    for p in extreme_points(r.outer) {
      lo = v2(fmin(lo.x, p.x), fmin(lo.y, p.y))
      hi = v2(fmax(hi.x, p.x), fmax(hi.y, p.y))
    }
  }
  if lo.x <= hi.x && lo.y <= hi.y {
    Some((lo, hi))
  } else {
    None
  }
}

///|
/// The profile point on the line of a member a Rotate step turns `t` (radians) further: the profile
/// turns about `centre`, which stays where it was, so the point on the line moves from `at`. From
/// crates/doc/src/eval_frame.rs.
pub fn turned_at(
  at : @values.Vec2,
  centre : @values.Vec2,
  t : Double,
) -> @values.Vec2 {
  let c = @det.cos(t)
  let s = @det.sin(t)
  let d = centre - at
  centre - v2(c * d.x + s * d.y, c * d.y - s * d.x)
}
