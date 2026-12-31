// Bosses and snap fits. Ported from `plastic_eval`, `body_under`, `local_frame` and
// `plastic_size` of `crates/doc/src/eval_more.rs`, `part_role` of `crates/doc/src/lineage.rs`
// and the moving of a placed feature with its named face of `with_named_face_points` of
// `crates/doc/src/eval.rs`.
//
// A root fillet, and a draft that comes from the design's plastic rule, are `NotCovered`.

///|
/// The smallest size a plastic feature's lengths may have, in millimetres.
const PLASTIC_MIN_SIZE : Double = 0.01

///|
/// `x` as Rust's `{:e}` writes it.
fn exponent_form(x : Double) -> String {
  let s = shown(x)
  let (sign, s) = match s.strip_prefix("-") {
    Some(rest) => ("-", rest.to_owned())
    None => ("", s)
  }
  let (whole, fraction) = match s.split_once(".") {
    Some((a, b)) => (a.to_owned(), b.to_owned())
    None => (s, "")
  }
  let digits = "\{whole}\{fraction}".trim_start(chars="0").to_owned()
  if digits.is_empty() {
    return "\{sign}0e0"
  }
  let power = digits.length() - fraction.length() - 1
  let digits = digits.trim_end(chars="0").to_owned()
  if digits.length() == 1 {
    "\{sign}\{digits}e\{power}"
  } else {
    "\{sign}\{digits[:1]}.\{digits[1:]}e\{power}"
  }
}

///|
fn plastic_size(
  feature : String,
  what : String,
  v : Double,
) -> Double raise Failure {
  if @values.is_finite(v) && v >= PLASTIC_MIN_SIZE {
    return v
  }
  let got = if v != 0.0 && v.abs() < 1.0e-3 {
    exponent_form(v)
  } else {
    shown(v)
  }
  raise Invalid(
    "the \{feature}'s \{what} must be at least \{shown(PLASTIC_MIN_SIZE)} mm (got \{got} mm)",
  )
}

///|
fn Run::plastic_length(
  self : Run,
  f : Feature,
  name : String,
) -> Double raise Failure {
  let feature = if f.kind == "boss" { "boss" } else { "snap fit" }
  plastic_size(feature, name, self.length_of(f, name))
}

///|
/// Axes with z along `z`, and x along `x` when given.
fn local_frame(
  z : @values.Vec3,
  x : @values.Vec3?,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise Failure {
  guard z.is_finite() && z.normalized() is Some(z) else {
    raise Invalid("direction")
  }
  let along = match x {
    Some(x) => (x - z.scale(x.dot(z))).normalized()
    None => None
  }
  let x = match along {
    Some(x) => x
    None => @geom.Vec3Geom::any_perp(z)
  }
  (x, z.cross(x), z)
}

///|
/// Where a plastic feature is placed, on its named face where that is now, and the body it
/// goes on.
fn Run::plastic_seat(
  self : Run,
  f : Feature,
) -> (@values.Vec3, Int32) raise Failure {
  let stored = vector_in(f.fields, "position")
  if !stored.is_finite() {
    raise Invalid("the position is out of range")
  }
  let named = field(f.fields, "body")
  let mut p = stored
  let mut on = None
  if f.names("face_names").get(0) is Some(name) && name != "" {
    let fields : Map[String, Json] = {
      "name": Json::string(name),
      "at": f.fields.get("position").unwrap_or(Json::null()),
    }
    if named is Some(body) {
      fields["body"] = body
    }
    let hit = self.found_face(f, fields) catch {
      // Of faces that all may be it, the one the pick is on.
      NotCovered(why) => {
        let owner = match named {
          Some(String(body)) => self.find(body)
          _ => None
        }
        guard FaceFinder::new(self, f).locate(
            owner,
            face_written_now(name),
            stored,
          )
          is At(b, i) &&
          self.bodies[b].shape.brep is Some(brep) else {
          raise NotCovered(why)
        }
        let body = self.bodies[b]
        let by = self.seen_from(f, body)
        { body, brep, face: brep.faces[i], by, at: into_body(by, stored), }
      }
      why => raise why
    }
    guard hit.by.is_identity() else {
      raise NotCovered("a \{f.kind} on a body of another component")
    }
    guard flat_side(hit.face.surface) is Some((point, normal)) else {
      raise NotCovered("a \{f.kind} on a curved face")
    }
    let q = stored - normal.scale((stored - point).dot(normal))
    if (q - stored).len() > 1.0e-9 {
      p = q
    }
    on = self.find(hit.body.name)
  }
  let at = match named {
    Some(String(body)) =>
      match self.find(body) {
        Some(i) => Some(i)
        None => raise Unknown("body `\{body}`")
      }
    _ => if self.bodies.length() == 1 { Some(0) } else { on }
  }
  let frame = self.document.component_transform(f.component)
  let found = []
  for i, body in self.bodies {
    if at is Some(at) && at != i {
      continue
    }
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("`\{body.name}`, which this step works on,")
    }
    let tolerance = fmax(exact_size(brep) * 1.0e-5, 1.0e-4)
    if outer_box(brep).grown(tolerance).apart({ lo: p, hi: p, }) {
      if at is Some(_) {
        raise Invalid(
          "the plastic feature's placement is no longer on its body face",
        )
      }
      continue
    }
    // The skin passes within the tolerance where the material starts or ends there. A probe
    // that runs along the skin tells nothing.
    let mut on_skin = false
    let mut unread = None
    for d in [@values.vec3_x, @values.vec3_y, @values.vec3_z] {
      let around = [p + d.scale(tolerance), p - d.scale(tolerance)]
      let inside = @boolean.contains(brep, around[:]) catch {
        e => {
          unread = Some(e.message())
          continue
        }
      }
      if inside.any(x => x) && !inside.all(x => x) {
        on_skin = true
      }
    }
    if !on_skin && unread is Some(why) {
      raise NotCovered("telling which body a \{f.kind} is on (\{why})")
    }
    if on_skin {
      if self.world(body) != frame {
        raise NotCovered("a \{f.kind} on a body of another component")
      }
      found.push(i)
    }
  }
  match found {
    [one] => (p, one)
    _ => raise NotCovered("telling which body a \{f.kind} is on")
  }
}

///|
/// The prism over a region as the part `part` of a feature (`part_tool`).
fn part_prism(
  part : String,
  plane : @values.Plane,
  region : @values.Region2,
  lo : Double,
  hi : Double,
  slope : Double,
) -> Tool raise Failure {
  let made = try {
    if slope == 0.0 {
      Some(@extrude.extrude_region(plane, region, lo, hi))
    } else {
      @extrude.extrude_tapered(plane, region, lo, hi, slope)
    }
  } catch {
    e => raise extrude_failure(e)
  }
  guard made is Some(made) else {
    raise NotCovered("a \{part} with such a draft")
  }
  // The segments are counted through all its loops.
  let first = [0, region.outer.segs.length()]
  for hole in region.holes {
    first.push(first[first.length() - 1] + hole.segs.length())
  }
  let roles = made.origins.map(origin => {
    match origin {
      StartCap => ["\{part}:base"]
      EndCap => ["\{part}:top"]
      Side(loop_=l, segments=[k]) =>
        match first.get(l) {
          Some(0) => ["\{part}:side:\{k}"]
          // up to version 21 each loop was counted anew
          Some(before) =>
            ["\{part}:side:\{before + k}", "\{FORMER}\{part}:side:\{k}"]
          None => []
        }
      _ => []
    }
  })
  { brep: made.brep, roles, prism: None, }
}

///|
/// The plane at `origin` along `x` and `y`.
fn plastic_plane(
  what : String,
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
) -> @values.Plane raise Failure {
  match @geom.plane_new(origin, x, y) {
    Some(plane) => plane
    None => raise Invalid("\{what} frame")
  }
}

///|
/// A length a feature may leave out.
fn Run::length_or(
  self : Run,
  f : Feature,
  name : String,
  other : Double,
) -> Double raise Failure {
  if field(f.fields, name) is Some(_) {
    self.length_of(f, name)
  } else {
    other
  }
}

///|
fn Run::boss_step(self : Run, f : Feature) -> Unit raise Failure {
  let (p, at) = self.plastic_seat(f)
  let target = self.bodies[at].name
  let r0 = self.plastic_length(f, "diameter") / 2.0
  let h = self.plastic_length(f, "height")
  let dr = if field(f.fields, "draft") is Some(_) {
    self.value_of(f.fields, "draft", Angle)
  } else {
    self.document.plastic_values(target).map_or(0.0, r => r.draft)
  }
  if field(f.fields, "fillet") is Some(_) && self.length_of(f, "fillet") != 0.0 {
    ignore(self.plastic_length(f, "fillet"))
    raise NotCovered("a boss with a root fillet")
  }
  let r_top = r0 - h * @det.tan(dr)
  if !(r_top > 0.0) {
    raise Invalid("the draft closes the boss before its top")
  }
  let direction = match f.fields.get("direction") {
    None => @values.vec3_z
    json => self.triple(json, Unitless)
  }
  let (x, y, _) = local_frame(direction, None)
  let base = plastic_plane("boss", p, x, y)
  let disc = (r : Double) => {
    (
      { outer: @values.Loop2::circle(@values.vec2(0.0, 0.0), r), holes: [], } :
      @values.Region2)
  }
  let slope = if dr.abs() > 1.0e-12 { @det.tan(-dr) } else { 0.0 }
  let tools = [part_prism("post", base, disc(r0), 0.0, h, slope)]
  if field(f.fields, "ribs") is Some(_) {
    let n = self.value_of(f.fields, "ribs", Unitless).round()
    if !(n >= 0.0 && n <= 64.0) {
      raise Invalid("0…64 ribs")
    }
    let t = self.length_or(f, "rib_thickness", r0 * 0.3)
    let l = self.length_or(f, "rib_length", r0)
    let hr = h - self.length_or(f, "rib_offset", 0.0)
    // Inside the post all the way up.
    let inner = if r_top < 0.5 * r0 { 0.5 * r_top } else { 0.5 * r0 }
    if n > 0.0 {
      ignore(plastic_size("boss", "rib_thickness", t))
      ignore(plastic_size("boss", "rib_length", l))
      ignore(plastic_size("boss", "rib height (height less rib_offset)", hr))
    }
    for k in 0..<n.to_int() {
      let a = TAU * k.to_double() / n
      let (c, s) = (@det.cos(a), @det.sin(a))
      let rib = plastic_plane(
        "rib",
        p,
        x.scale(c) + y.scale(s),
        y.scale(c) - x.scale(s),
      )
      let half = t / 2.0
      let outline = @values.Loop2::polygon([
        @values.vec2(inner, -half),
        @values.vec2(r0 + l, -half),
        @values.vec2(r0 + l, half),
        @values.vec2(inner, half),
      ])
      tools.push(
        part_prism("rib\{k}", rib, { outer: outline, holes: [], }, 0.0, hr, 0.0),
      )
    }
  }
  let bore = if field(f.fields, "hole_diameter") is Some(_) {
    let rh = self.plastic_length(f, "hole_diameter") / 2.0
    let depth = if field(f.fields, "hole_depth") is Some(_) {
      self.plastic_length(f, "hole_depth")
    } else {
      h
    }
    // A flared post is narrowest at the hole's bottom.
    let bottom = r0 + (r_top - r0) * fmax(h - depth, 0.0) / h
    if !(rh > 0.0 && rh < r_top && rh < bottom && depth > 0.0) {
      raise Invalid("the boss hole must fit inside the boss")
    }
    Some(part_prism("hole", base, disc(rh), h - depth, h, 0.0))
  } else {
    None
  }
  let key = "boss|\{f.id}|\{tools.map(t => brep_key(t.brep)).join("|")}"
  self.apply(f, key, tools, "join", [target])
  if bore is Some(bore) {
    self.apply(f, "\{key}|hole|\{brep_key(bore.brep)}", [bore], "cut", [target])
  }
  // Copies would need both steps.
  self.sources.remove(f.id)
}

///|
fn Run::snap_fit_step(self : Run, f : Feature) -> Unit raise Failure {
  let (p, at) = self.plastic_seat(f)
  let l = self.plastic_length(f, "length")
  let t = self.plastic_length(f, "thickness")
  let w = self.plastic_length(f, "width")
  let cd = self.plastic_length(f, "catch_depth")
  let cl = self.plastic_length(f, "catch_length")
  let y0 = if field(f.fields, "base_height") is Some(_) {
    -self.plastic_length(f, "base_height")
  } else {
    0.0
  }
  if !(cl < l) {
    raise Invalid("the snap fit's catch must be shorter than its arm")
  }
  let direction = match f.fields.get("direction") {
    None => @values.vec3_z
    json => self.triple(json, Unitless)
  }
  let (x, y, z) = local_frame(
    direction,
    Some(self.triple(f.fields.get("hook"), Unitless)),
  )
  // The side: x toward the catch, y up the arm.
  let outline = @values.Loop2::polygon([
    @values.vec2(-t, y0),
    @values.vec2(0.0, y0),
    @values.vec2(0.0, l - cl),
    @values.vec2(cd, l - cl),
    @values.vec2(0.0, l),
    @values.vec2(-t, l),
  ])
  let plane = plastic_plane("snap fit", p - y.scale(w / 2.0), x, z)
  let (lo, hi) = if plane.normal().dot(y) >= 0.0 { (0.0, w) } else { (-w, 0.0) }
  let tool = part_prism(
    "arm",
    plane,
    { outer: outline, holes: [], },
    lo,
    hi,
    0.0,
  )
  let operation = if is_on(f.fields, "new_body") { "new_body" } else { "join" }
  self.apply(f, "snap|\{f.id}|\{brep_key(tool.brep)}", [tool], operation, [
    self.bodies[at].name,
  ])
}

///|
/// What tells one straight or tapered part from another: where its corners are.
fn brep_key(brep : @brep.Brep) -> String {
  "\{brep.faces.length()}:\{brep.vertices.map(v => vec_key(v.point)).join(",")}"
}
