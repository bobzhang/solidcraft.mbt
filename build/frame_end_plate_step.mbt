// Endplate Connectors: one end plate type fitted to many frame member ends, each getting an end
// plate, and a face plate when the type has one, drilled with the type's holes. Ported from
// `evaluate`, `end_frame`, `both_hands`, `place` and `cut_back` of `crates/doc/src/end_plate.rs`,
// and `member_pivot` of `eval_frame.rs` and `frame_paths.rs`; the plate's outline and the checks are
// `frame`'s (`end_plate.mbt`). The original keeps plate solids between evaluations; here each step
// builds its own.

///|
/// Most ends one Endplate Connector fits.
const MAX_PLATED : Int32 = 256

///|
/// Where one end's plate goes. `plane` holds the profile's centre on the end face and the profile's x
/// and y there; the plate stands on the face's outward side, `plane.normal() * hand`.
priv struct EndFrame {
  plane : @values.Plane
  hand : Double
  variant : @frame.EndVariant
  body : String
  /// The feature's frame to the member's own.
  to_member : Placement
  /// The member's length as cut, and out of it at this end along its line.
  len : Double
  out : @values.Vec3
  /// Whether it is the end of the member's line, not its start.
  at_end : Bool
  /// The projected section in plate mm: outer loop first, then holes.
  section : Array[Array[@values.Vec2]]
}

///|
/// The frame member and its line whose body a face is picked on; `None` where it is on none
/// (`end_cap::member`).
fn Run::picked_member(
  self : Run,
  fields : Map[String, Json],
) -> (UInt64, String)? raise Failure {
  guard held_target(fields) is Some(target) &&
    text_in(target, "body") is Some(body) &&
    whole(target.get("origin_feature")) is Some(origin) &&
    self.document.feature(origin) is Some({ kind: "frame_member", .. }) else {
    return None
  }
  if self.frames_left.contains(origin) {
    raise NotCovered("an end plate on a frame that can't be rebuilt yet")
  }
  self.line_of_body(origin, body).map(line => (origin, line))
}

///|
/// The middle of a member's line moved onto the profile's centre: a point the member's own turn
/// leaves where it is (`member_pivot`).
fn Run::member_pivot(
  self : Run,
  feature : UInt64,
  line : String,
) -> @values.Vec3 raise Failure {
  let centre = (regions : Array[@values.Region2]) => {
    @frame.anchor_point(regions, Center)
  }
  if self.frame_paths.search_by(r => r.feature == feature && r.line == line)
    is Some(i) {
    let r = self.frame_paths[i]
    guard r.straight is Some((plane, length)) else {
      raise Invalid("not supported yet: rotation on curved frame members")
    }
    return plane.to_world(centre([r.region])) +
      plane.normal().scale(length * 0.5)
  }
  guard self.frame_members.search_by(r => r.feature == feature && r.line == line)
    is Some(i) else {
    raise Unknown("line `\{line}` of the member feature")
  }
  let r = self.frame_members[i]
  let s = r.stock.member_at(r.at)
  (r.stock.placed)(r.at, s.a).to_world(centre(r.stock.regions)) +
  (s.b - s.a).scale(0.5)
}

///|
/// Whether a member (its line from `plane`'s origin, `len` long) has a face at its end `at` that is
/// neither flat nor runs along it: the saddle a tube fitted or coped to a round one ends in.
fn curved_end(
  brep : @brep.Brep,
  plane : @values.Plane,
  at : Double,
  len : Double,
) -> Bool raise Failure {
  let axis = plane.normal()
  let points = brep.edges.map(e => edge_points(e, 0.05))
  brep.faces.any(face => {
    if flat_side(face.surface) is Some(_) {
      return false
    }
    if face.surface is Cylinder(frame~, ..) &&
      frame.x_axis.cross(frame.y_axis).dot(axis).abs() > 1.0 - 1.0e-9 {
      return false
    }
    let mut any = false
    for ring in face.loops {
      guard ring is Edges(edges~) else { continue }
      for use_ in edges {
        for p in points.get(use_.edge).unwrap_or([]) {
          any = true
          if ((p - plane.origin).dot(axis) - at).abs() >= len / 2.0 {
            return false
          }
        }
      }
    }
    any
  })
}

///|
/// The plate's frame at one end, in the feature's component: any flat face at an end of its member,
/// however it is cut about one profile axis (`end_frame`).
fn Run::end_frame(
  self : Run,
  f : Feature,
  end : Map[String, Json],
) -> EndFrame raise Failure {
  let lost = Failure::Invalid("the end is no longer on its member")
  let not_flat = Failure::Invalid(
    "this end isn't flat; a plated end needs a plain cut (turn off fitting for this member)",
  )
  let not_end = Failure::Invalid("the picked face is not an end of the member")
  let degenerate = Failure::Invalid("the member's placement is degenerate")
  guard end.get("plane") is Some(Object(fields)) &&
    end.get("member") is Some(Object(member_)) &&
    whole(member_.get("feature")) is Some(member_id) &&
    member_.get("line") is Some(String(member_line)) else {
    raise bad_frame("an end plate's `ends`")
  }
  guard text_in(fields, "type") is Some("face") &&
    held_target(fields) is Some(target) &&
    text_in(target, "body") is Some(name) else {
    raise lost
  }
  guard self.picked_member(fields) is Some((source, line)) &&
    source == member_id &&
    line == member_line else {
    raise lost
  }
  guard self.find(name) is Some(at) && self.bodies[at].shape.brep is Some(brep) else {
    raise lost
  }
  let body = self.bodies[at]
  if !body.missing().is_empty() {
    raise NotCovered("an end plate on a member that lacks a step")
  }
  guard self.document.feature(source) is Some(frame) else { raise lost }
  let section = self.end_section(source, line)
  let pivot = self.member_pivot(source, line)
  let len = section.length
  let by = self.seen_from(f, body)
  guard by.inverse() is Some(back) else { raise degenerate }
  let hits = self.supported_faces(f, fields, name, "", one=false) catch {
    e => {
      // The flat face is gone: fitted or coped to a round member, its end is now curved.
      let p = back.point(stored_plane(fields.get("plane")).origin)
      let along = (p - section.plane.origin).dot(section.plane.normal())
      let end = if along < len / 2.0 { 0.0 } else { len }
      if curved_end(brep, section.plane, end, len) {
        raise not_flat
      }
      raise match e {
        NotCovered(_) => e
        Invalid(_) => not_flat
        _ => lost
      }
    }
  }
  guard hits is [hit, ..] &&
    flat_side(hit.face.surface) is Some((on, normal)) &&
    looks_out(hit.brep, hit.face) is Some(forward) else {
    raise not_flat
  }
  guard by.vector(if forward { normal } else { -normal }).normalized()
    is Some(n) &&
    by.plane(section.plane) is Some(sec) else {
    raise degenerate
  }
  let on = by.point(on)
  let pivot = by.point(pivot)
  let axis = sec.normal()
  // Along the member's line, onto the face.
  let across = n.dot(axis)
  let onto = (v : @values.Vec3) => v - axis.scale(n.dot(v) / across)
  let origin = pivot + axis.scale((on - pivot).dot(n) / across)
  let at = (origin - sec.origin).dot(axis)
  // Which end: the nearer one; the face's normal must look out of the member there.
  let out = if at < len / 2.0 { -axis } else { axis }
  // Not clearly away from the member: a face across its middle (a notch, a cope) or along it.
  if !(n.dot(out) > 1.0e-3) {
    raise not_end
  }
  // Facing out but set back from the end (a notch's or a cope's step): the end's face reaches as far
  // out as the member does.
  let slack = 1.0e-3 * fmax(len, 1.0)
  let mut far = @double.neg_infinity
  let mut on_face = @double.neg_infinity
  for v in brep.vertices {
    let p = by.point(v.point)
    let reach = out.dot(p)
    far = fmax(far, reach)
    if (p - on).dot(n).abs() < slack {
      on_face = fmax(on_face, reach)
    }
  }
  if far.is_finite() && !(on_face >= far - slack) {
    raise not_end
  }
  let (tilt, tilt_axis, sign) = @frame.tilt_of(axis, n, sec.x, sec.y) catch {
    e => raise frame_failure(e)
  }
  if !(at >= -len / 2.0 && at <= 1.5 * len) {
    raise lost
  }
  let (sx, sy) = (onto(sec.x), onto(sec.y))
  let (kx, ky) = (sx.len(), sy.len())
  guard @geom.plane_new(origin, sx, sy) is Some(plane) else { raise degenerate }
  let profile = match frame.fields.get("profile") {
    Some(Object({ "source": String("library"), "profile"? : spec, .. })) =>
      Some(self.library_profile(spec).0)
    _ => None
  }
  // The section about the pivot, stretched as the cut lays it on the face.
  let (pu, pv) = (
    (pivot - sec.origin).dot(sec.x),
    (pivot - sec.origin).dot(sec.y),
  )
  {
    plane,
    hand: if plane.normal().dot(n) < 0.0 {
      -1.0
    } else {
      1.0
    },
    variant: {
      profile,
      tilt,
      axis: tilt_axis,
      sign: if @frame.symmetric_about(profile, tilt_axis) {
        None
      } else {
        Some(sign)
      },
    },
    body: name,
    to_member: back,
    len,
    out,
    at_end: at >= len / 2.0,
    section: [section.region.outer, ..section.region.holes].map(ring => {
      @profile.Loop2Geom::polyline(ring, 0.05).items.map(q => {
        @values.vec2((q.x - pu) * kx, (q.y - pv) * ky)
      })
    }),
  }
}

///|
/// The way out of the member through the end's face.
fn EndFrame::normal(self : EndFrame) -> @values.Vec3 {
  self.plane.normal().scale(self.hand)
}

///|
/// The section where the member, cut back `depth` behind its end face, meets the plane there: the end
/// plate's back face (`section_at`). Every line along the member reaches it `depth / cos θ` back, so
/// on a face tilted by θ the section moves `depth·tan θ` along the tilt.
#warnings("-unused_value")
fn EndFrame::section_at(
  self : EndFrame,
  depth : Double,
) -> Array[Array[@values.Vec2]] {
  let across = self.normal().dot(self.out)
  if !(depth.is_finite() && across > 1.0e-3) {
    return self.section
  }
  let back = self.out.scale(-depth / across)
  let d = @values.vec2(self.plane.x.dot(back), self.plane.y.dot(back))
  self.section.map(ring => ring.map(q => q + d))
}

///|
/// How deep a cut parallel to the end face goes before it meets the member's other end: less than its
/// length on a mitred end's short side (`back`).
fn Run::depth_behind(self : Run, fr : EndFrame) -> Double raise Failure {
  guard self.find(fr.body) is Some(i) &&
    self.bodies[i].shape.brep is Some(brep) &&
    fr.to_member.inverse() is Some(by) else {
    return fr.len
  }
  let n = fr.normal()
  let mut depth = fr.len
  for edge in brep.edges {
    for p in edge_points(edge, 0.05) {
      let from = by.point(p) - fr.plane.origin
      if from.dot(fr.out) < -fr.len / 2.0 {
        depth = fmin(depth, -from.dot(n))
      }
    }
  }
  depth
}

///|
/// A plate's numbers: its outline, thickness and chamfers, its hole (none: the bolt's clearance), its
/// Hole Edge Limit (none: 0) and `slot` (`nums`).
fn Run::plate_nums(
  self : Run,
  f : Feature,
  plate : Json?,
  owner : Map[String, Json],
  hole? : Double,
) -> @frame.PlateNums raise Failure {
  guard plate is Some(Object(plate)) &&
    plate.get("chamfer") is Some(Object(chamfer)) &&
    plate
    .keys()
    .all(k => {
      k
      is ("x0"
      | "x1"
      | "y0"
      | "y1"
      | "thickness"
      | "hole"
      | "edge_limit"
      | "chamfer")
    }) else {
    raise bad_frame("an end plate's `plate`")
  }
  let len = (name : String) => self.value_of(plate, name, Length)
  let cut = (name : String) => self.value_of(chamfer, name, Length)
  {
    x0: len("x0"),
    x1: len("x1"),
    y0: len("y0"),
    y1: len("y1"),
    t: len("thickness"),
    hole: match (field(plate, "hole"), hole) {
      (Some(_), _) => len("hole")
      (None, Some(own)) => own
      (None, None) => @frame.clearance(self.value_of(f.fields, "bolt", Length))
    },
    slot: self.value_of(owner, "slot", Length),
    limit: if field(plate, "edge_limit") is Some(_) {
      len("edge_limit")
    } else {
      0.0
    },
    corner: cut("corner"),
    top: cut("top"),
    bottom: cut("bottom"),
    hole_top: cut("hole_top"),
    hole_bottom: cut("hole_bottom"),
  }
}

///|
/// The holes' centres.
fn Run::plate_holes(
  self : Run,
  f : Feature,
) -> Array[@frame.HoleAt] raise Failure {
  let holes = list_in(f.fields, "holes")
  if holes.length() > @frame.MAX_PLATE_HOLES {
    raise Invalid("a plate has at most \{@frame.MAX_PLATE_HOLES} holes")
  }
  holes.map(h => {
    guard h is Object(h) else { raise bad_frame("an end plate's `holes`") }
    {
      x: self.value_of(h, "x", Length),
      y: self.value_of(h, "y", Length),
      vertical: is_on(h, "vertical"),
    }
  })
}

///|
/// The type's variant as the design holds it.
fn Run::end_variant(
  self : Run,
  json : Json?,
) -> @frame.EndVariant raise Failure {
  let bad = bad_frame("an end plate's `variant`")
  guard json is Some(Object(v)) &&
    v.get("tilt") is Some(Number(tilt, ..)) &&
    v.get("profile") is Some(Object(profile)) else {
    raise bad
  }
  let axis : @frame.TiltAxis = match v.get("axis") {
    Some(String("x")) => X
    Some(String("y")) => Y
    _ => raise bad
  }
  let sign = match field(v, "sign") {
    None => None
    Some(Number(s, ..)) => Some(if s < 0.0 { -1 } else { 1 })
    _ => raise bad
  }
  let profile = match profile.get("source") {
    Some(String("library")) =>
      Some(
        self.library_profile(profile.get("profile")).0 catch {
          NotCovered(why) => raise NotCovered(why)
          e => raise Invalid("the profile can't be worked out: \{e.message()}")
        },
      )
    Some(String("sketch")) => None
    _ => raise bad
  }
  { profile, tilt, axis, sign, }
}

///|
/// The plate as a solid in its own coordinates: its region from the face against the member (z = 0) to
/// the one away from it, its edges chamfered (`build_plate_solid`).
fn end_plate_solid(
  p : @frame.PlateNums,
  holes : Array[@frame.HoleAt],
) -> @brep.Brep raise Failure {
  let region = try {
    @frame.check_end_plate(p)
    @frame.end_plate_region(p, holes)
  } catch {
    e => raise frame_failure(e)
  }
  let mut brep = prism_of(@values.plane_xy, region, 0.0, p.t).brep
  // An edge is picked by the middle of the segment it was swept from, at its face's height.
  let picks = (loops : Array[@values.Loop2], z : Double) => {
    let out = []
    for l in loops {
      for s in l.segs {
        let m = @profile.Seg2Geom::mid(s)
        out.push(@values.vec3(m.x, m.y, z))
      }
    }
    out
  }
  let outline = [region.outer]
  for
    cut in [
      (outline, p.top, p.t),
      (outline, p.bottom, 0.0),
      (region.holes, p.hole_top, p.t),
      (region.holes, p.hole_bottom, 0.0),
    ] {
    if cut.1 > @frame.PLATE_TOL && !cut.0.is_empty() {
      brep = (@dress.chamfer(
          brep,
          @dress.EdgePicks::at(picks(cut.0, cut.2)),
          cut.1,
        ) catch {
          e => raise dress_failure(e, "chamfering")
        }).body
    }
  }
  brep
}

///|
/// A plate for the ends of each hand, its faces named by their places: the left-handed one is its
/// mirror image, so that placing it with its x reversed is a rigid motion (`both_hands`).
fn both_hands(
  f : Feature,
  p : @frame.PlateNums,
  holes : Array[@frame.HoleAt],
  ends : Array[EndFrame],
  make~ : (@frame.PlateNums, Array[@frame.HoleAt]) -> @brep.Brep raise Failure = end_plate_solid,
  what~ : String = "end plate",
) -> (Operand?, Operand?) raise Failure {
  let built = (p : @frame.PlateNums, holes : Array[@frame.HoleAt]) => {
    let brep = make(p, holes)
    let key = [
      what,
      f.id.to_string(),
      ..[
        p.x0,
        p.x1,
        p.y0,
        p.y1,
        p.t,
        p.hole,
        p.slot,
        p.corner,
        p.top,
        p.bottom,
        p.hole_top,
        p.hole_bottom,
      ].map(bits),
      ..holes.map(h => "\{bits(h.x)},\{bits(h.y)},\{h.vertical}"),
    ].join("|")
    let names = numbered_names(brep, f.id)
    ({ brep, names, key, trace: None, } : Operand)
  }
  let right = if ends.any(e => e.hand > 0.0) {
    Some(built(p, holes))
  } else {
    None
  }
  let left = if ends.any(e => e.hand < 0.0) {
    Some(
      built({ ..p, x0: -p.x1, x1: -p.x0, }, holes.map(h => { ..h, x: -h.x, })),
    )
  } else {
    None
  }
  (right, left)
}

///|
/// The plate of `fr`'s hand, its face against the member `z0` out along the end's outward normal
/// (`place`).
fn EndFrame::plated(
  self : EndFrame,
  solids : (Operand?, Operand?),
  z0 : Double,
) -> Operand raise Failure {
  guard (if self.hand < 0.0 { solids.1 } else { solids.0 }) is Some(solid) else {
    raise Invalid("the plate for this end wasn't built")
  }
  let (x, y, n) = (self.plane.x.scale(self.hand), self.plane.y, self.normal())
  let o = self.plane.origin + n.scale(z0)
  solid.at({
    columns: [
      [x.x, x.y, x.z, 0.0],
      [y.x, y.y, y.z, 0.0],
      [n.x, n.y, n.z, 0.0],
      [o.x, o.y, o.z, 1.0],
    ],
  })
}

///|
/// The member cut back `depth` from its end by a slab wider than the profile, from `depth` behind the
/// end face to past it: its place and its new shape (`cut_back`).
fn Run::member_cut_back(
  self : Run,
  f : Feature,
  fr : EndFrame,
  depth : Double,
) -> (Int32, Shape) raise Failure {
  guard self.find(fr.body) is Some(i) else {
    raise Invalid("the member's body no longer exists")
  }
  let bb = @geom.Aabb2::from_iter(fr.section[0].iter())
  let size = bb.max - bb.min
  // Behind a face tilted by θ the section lies `depth·tan θ` further along the tilt.
  let m = 1.0 +
    0.01 * (size.x * size.x + size.y * size.y).sqrt() +
    depth * @det.tan(fr.variant.tilt).abs()
  let (lo, hi) = (bb.min - @values.vec2(m, m), bb.max + @values.vec2(m, m))
  let slab : @values.Region2 = {
    outer: @values.Loop2::polygon([
      lo,
      @values.vec2(hi.x, lo.y),
      hi,
      @values.vec2(lo.x, hi.y),
    ]),
    holes: [],
  }
  guard fr.to_member.plane(fr.plane) is Some(at) else {
    raise Invalid("the member's placement is degenerate")
  }
  // Along the plane's normal, which is the outward one only for a right-handed end.
  let (a, b) = if fr.hand > 0.0 { (-depth, m) } else { (-m, depth) }
  let tool = numbered_prism(f, at, slab, a, b)
  let shape = self.after_boolean(f, fr.body, self.bodies[i].shape, tool, Cut)
  if shape.brep is None {
    raise Invalid("cutting the member back for an inward plate left nothing")
  }
  (i, shape)
}

///|
/// An Endplate Connector (`evaluate`): each plate solid once per hand, then per end one placed copy,
/// and the inward cut. An end that is lost or no longer fits is skipped and told of; the step fails
/// only when every end is.
fn Run::frame_end_plate_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("an end plate", [
    "mark", "variant", "ends", "plate", "holes", "bolt", "slot", "face", "mating",
    "direction",
  ])
  guard text_in(f.fields, "mark") is Some(mark) else {
    raise bad_frame("an end plate's `mark`")
  }
  if field(f.fields, "face") is Some(_) && field(f.fields, "mating") is Some(_) {
    raise Invalid(
      "an Endplate Connector has a face plate or a mating surface, not both",
    )
  }
  let ends = list_in(f.fields, "ends").map(end => {
    guard end is Object(end) && whole(end.get("number")) is Some(number) else {
      raise bad_frame("an end plate's `ends`")
    }
    (number, end)
  })
  if ends.is_empty() {
    raise Invalid("pick at least one member end")
  }
  if ends.length() > MAX_PLATED {
    raise Invalid("an Endplate Connector fits at most \{MAX_PLATED} ends")
  }
  let ep = self.plate_nums(f, f.fields.get("plate"), f.fields)
  let fp = match field(f.fields, "face") {
    None => None
    Some(Object(face)) =>
      Some(self.plate_nums(f, face.get("plate"), face, hole=ep.hole))
    _ => raise bad_frame("an end plate's `face`")
  }
  let holes = self.plate_holes(f)
  let inward = match field(f.fields, "direction") {
    None | Some(String("outward")) => false
    Some(String("inward")) => true
    _ => raise bad_frame("an end plate's `direction`")
  }
  let (t, ft) = (
    ep.t,
    match fp {
      Some(p) => p.t
      None => 0.0
    },
  )
  let want = Some(self.end_variant(f.fields.get("variant"))) catch {
    Invalid(why) if why.has_prefix("the profile can't") => None
    e => raise e
  }
  let skipped : Array[String] = []
  let skip = (name : String, e : Failure) => {
    if e is NotCovered(_) {
      raise e
    }
    skipped.push("\{name}: \{e.message()}")
  }
  let fitted : Array[(Int32, String, EndFrame)] = []
  for i, end in ends {
    let name = "\{mark}.\{end.0}"
    let fr = self.end_frame(f, end.1) catch {
      e => {
        skip(name, e)
        continue
      }
    }
    let why = match want {
      Some(want) => @frame.misfit(want, fr.variant)
      None => Some(self.unreadable_variant(f))
    }
    if why is Some(why) {
      skipped.push("\{name}: \{why}")
      continue
    }
    if inward && t + ft >= self.depth_behind(fr) - 1.0e-3 {
      skipped.push(
        "\{name} needs a longer member for an inward plate \{@frame.short(t + ft)} mm thick",
      )
      continue
    }
    let same = fitted.search_by(o => {
      o.2.body == fr.body &&
      o.2.plane.origin.dist(fr.plane.origin) < 1.0e-6 &&
      o.2.normal().dot(fr.normal()) > 1.0 - 1.0e-9
    })
    if same is Some(k) {
      skipped.push("\{name}: the same end as \{fitted[k].1}")
      continue
    }
    fitted.push((i, name, fr))
  }
  let frames = fitted.map(e => e.2)
  let end_solids = both_hands(f, ep, holes, frames)
  let face_solids = match fp {
    Some(p) => Some(both_hands(f, p, holes, frames))
    None => None
  }
  let (end_z, face_z) = if inward { (-(t + ft), -ft) } else { (0.0, t) }
  // Body-name slots are fixed by end: 2·i for end i's plate, 2·i + 1 for its face plate. A stored name
  // in its slot wins.
  let stored = (slot : Int32) => {
    match f.body_names.get(slot) {
      Some(n) if !n.is_empty() => Some(n)
      _ => None
    }
  }
  // The ends that got their plate, for the mating faces.
  let placed : Array[(Map[String, Json], EndFrame)] = []
  for e in fitted {
    let (i, name, fr) = e
    let labels = if face_solids is Some(_) {
      [(2 * i, name), (2 * i + 1, "\{name} FP")]
    } else {
      [(2 * i, name)]
    }
    let (cut, plates) = try {
      let names = labels.map(l => stored(l.0).unwrap_or(l.1))
      for k, n in names {
        if self.find(n) is Some(_) || names[:k].contains(n) {
          raise Failure::Invalid("another body is already named \{n}")
        }
      }
      let cut = if inward {
        Some(self.member_cut_back(f, fr, t + ft))
      } else {
        None
      }
      let plates = [fr.plated(end_solids, end_z)]
      if face_solids is Some(s) {
        plates.push(fr.plated(s, face_z))
      }
      (cut, plates)
    } catch {
      e => {
        skip(name, e)
        continue
      }
    }
    if cut is Some((i, shape)) {
      self.change(i, shape)
    }
    for k, plate in plates {
      let (slot, label) = labels[k]
      let name = if stored(slot) is Some(_) {
        self.new_name(f, slot)
      } else {
        label
      }
      self.apply_operands(f, [plate], "new_body", [], _ => name) |> ignore
      self.on_ends.push((fr.body, fr.at_end, name))
    }
    placed.push((ends[i].1, fr))
  }
  if placed.is_empty() {
    raise Invalid(skipped.get(0).unwrap_or("no end takes a plate"))
  }
  // The mating faces, found with every plate placed and nothing cut into them yet, then their holes
  // cut; their check lines join the warnings.
  if field(f.fields, "mating") is Some(_) {
    let report = self.mate_plates(f, mark, ep, holes, inward, placed)
    skipped.append(report.lines)
    self.mating[f.id] = report
  }
  if import_warning(skipped) is Some(warning) {
    self.notes.push(warning)
  }
}

///|
/// Why the type's own profile can't be read.
fn Run::unreadable_variant(self : Run, f : Feature) -> String raise Failure {
  let _ = self.end_variant(f.fields.get("variant")) catch {
    Invalid(why) => return why
    e => raise e
  }
  "the profile can't be worked out"
}
