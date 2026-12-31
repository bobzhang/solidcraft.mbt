// Threads on the round wall of a shaft or a hole (`crates/doc/src/eval_thread.rs`,
// `crates/kernel-solidcore/src/topo.rs` for the wall and what lies past it). A thread that is
// only noted changes nothing but its chamfered ends; a modelled one is cut by
// `thread_cut.mbt`. The sizes are those of the package `threads`.

///|
/// A round wall: all of it that is one shaft or one hole.
priv struct Barrel {
  origin : @values.Vec3
  axis : @values.Vec3
  radius : Double
  /// Where it runs along the axis.
  lo : Double
  hi : Double
  internal : Bool
  faces : Array[Int32]
}

///|
fn Barrel::along(self : Barrel, p : @values.Vec3) -> Double {
  (p - self.origin).dot(self.axis)
}

///|
/// How an end of a thread meets its wall.
#derive(Eq)
priv enum ThreadEnd {
  FreeEnd
  InsideEnd
  ClosedEnd
  ShoulderEnd
}

///|
/// What a Thread asks for, its expressions worked out.
priv struct ThreadAsk {
  series : @threads.Series?
  designation : String?
  class : String?
  hand : String
  starts : Int32
  modeled : Bool
  /// A modelled thread of a design of before format 77 is cut into its wall as it was drawn, with
  /// the basic groove.
  as_drawn : Bool
  tip : String
  angle : Double?
  depth : Double?
  cone_tip : Bool
  offset : Double
  clearance : Double
  length : Double?
  up_to : ThreadLimit?
  from : @values.Vec3?
  to_bottom : Bool
  by_drill : Bool
}

///|
priv enum ThreadLimit {
  UpToPoint(@values.Vec3)
  UpToPlane(@values.Vec3, @values.Vec3)
}

///|
/// A thread on its wall.
priv struct ThreadOn {
  body : Int32
  wall : Barrel
  thread : @threads.Thread
  groove : @threads.Groove
  class : String?
  left : Bool
  starts : Int32
  /// Where it runs along the wall's axis.
  start : Double
  end : Double
  ends : (ThreadEnd, ThreadEnd)
  /// The end it starts at: 0 or 1.
  side : Int32
  /// How far a clearance moves it from the material.
  shift : Double
  /// The radius of the wall the groove is cut from: the thread's own crest, or in an older
  /// design the wall as it was drawn (`ThreadAsk::face_as_drawn`).
  cut_r : Double
  /// A shoulder it stops at rises back beside it, where the groove goes through the air.
  rises : Bool
}

///|
fn thread_failure(e : @threads.Unread) -> Failure {
  match e {
    Refused(why) => Invalid(why)
    NotCovered(why) => NotCovered(why)
  }
}

///|
fn Run::thread_step(self : Run, f : Feature) -> Unit raise Failure {
  let picks = [vector_in(f.fields, "face")]
  for json in list_in(f.fields, "additional_faces") {
    picks.push(vector_in({ "at": json }, "at"))
  }
  let targets = f.names("target_bodies")
  if !targets.is_empty() {
    self.check_thread_targets(targets, picks.length())
  }
  if picks.length() > 1024 {
    raise Invalid("a Thread feature takes at most 1024 cylindrical faces")
  }
  let ask = self.thread_ask(f)
  let names = f.names("face_names")
  let on : Array[ThreadOn] = []
  for k, p in picks {
    let one = self.thread_on(
      f,
      targets.get(k),
      p,
      names.get(k).unwrap_or(""),
      ask,
    )
    // A wall picked twice is threaded once.
    if !on.any(t => t.body == one.body && t.wall.faces == one.wall.faces) {
      on.push(one)
    }
  }
  if ask.modeled && on.length() > 1 {
    raise NotCovered("a modelled thread on several walls")
  }
  let names = on.map(one => self.bodies[one.body].name)
  for k, one in on {
    if ask.modeled {
      self.cut_thread(f, one, ask)
    } else if ask.tip != "none" {
      self.cut_thread_ends(f, one, ask)
    }
    self.note_thread(names[k], {
      ..NotedThread::of(
        one.thread,
        f.id,
        one.wall.internal,
        one.wall.origin,
        one.wall.axis,
        (one.start, one.end),
        one.wall.radius,
      ),
      designation: kept_designation(ask.designation, one.thread),
      class: one.class,
      hand: if ask.hand == "both" {
        BothHands
      } else if one.left {
        LeftHand
      } else {
        RightHand
      },
      starts: one.starts,
      modeled: ask.modeled,
    })
  }
}

///|
/// The bodies a Thread names, one for each wall (`thread_target_bodies`).
fn Run::check_thread_targets(
  self : Run,
  targets : Array[String],
  picks : Int32,
) -> Unit raise Failure {
  if targets.length() != picks || targets.length() > 1024 {
    raise Invalid("a Thread target body is required for each selected face")
  }
  let mut owner = None
  for name in targets {
    guard self.find(name) is Some(i) else {
      if self.unsure {
        raise NotCovered("what it needs from an earlier step")
      }
      raise Invalid("Thread target body `\{name}` is missing or ambiguous")
    }
    let component = self.bodies[i].component
    if owner is Some(owner) && owner != component {
      raise Invalid(
        "all faces of one Thread feature must belong to the same component; create a separate Thread feature for each component",
      )
    }
    owner = Some(component)
  }
}

///|
/// Reads a Thread's options and refuses those that do not go together (`eval`).
fn Run::thread_ask(self : Run, f : Feature) -> ThreadAsk raise Failure {
  let fields = f.fields
  let modeled = is_on(fields, "modeled")
  let to_bottom = is_on(fields, "to_bottom")
  let fades = field(fields, "ease_out") is Some(_)
  if to_bottom && (!modeled || fades) {
    raise Invalid(
      "a thread runs to the bottom only when it is modelled and its end does not fade out",
    )
  }
  let given = (name : String, kind : @expr.Kind) => {
    if field(fields, name) is None {
      None
    } else {
      Some(self.value_of(fields, name, kind))
    }
  }
  let offset = given("offset", Length).unwrap_or(0.0)
  let clearance = given("clearance", Length).unwrap_or(0.0)
  if !(clearance >= 0.0 && @values.is_finite(clearance)) {
    raise Invalid(
      "a thread's clearance is 0 or more: how far its profile moves away from the material, in mm",
    )
  }
  if clearance > 0.0 && !modeled {
    raise Invalid(
      "a clearance moves a modelled thread's profile: set `modeled: true`, or leave the clearance out",
    )
  }
  if !(offset >= 0.0 && @values.is_finite(offset)) {
    raise Invalid(
      "a thread's offset must be 0 or more: it is how far from the end it starts at (`from`) the thread starts",
    )
  }
  let tip = f.text("tip", "none")
  if !(tip is ("none" | "start" | "end" | "both")) {
    raise Invalid("damaged design: `tip` is no end of a thread")
  }
  if offset > 0.0 && tip == "start" {
    raise Invalid(
      "a chamfered tip at the start needs the thread to start at a free end, and with an offset it starts inside the face: leave out the offset, or chamfer only the far end with `tip: end`",
    )
  }
  let length = given("length", Length)
  let up_to = match (length, field(fields, "up_to")) {
    (None, Some(Object(limit))) =>
      match limit {
        { "face": at, .. } =>
          Some(ThreadLimit::UpToPoint(vector_in({ "at": at }, "at")))
        { "plane": plane, .. } => {
          let plane = self.plane(f, Some(plane), 0).plane
          Some(UpToPlane(plane.origin, plane.normal()))
        }
        _ => raise Invalid("damaged design: `up_to` is no limit of a thread")
      }
    _ => None
  }
  if fades && !modeled {
    raise Invalid("a runout is cut only on a modelled thread")
  }
  if fades {
    raise NotCovered("a thread that fades out")
  }
  let series = f.text("series", "iso_metric_coarse")
  let series = if is_on(fields, "series_from_designation") {
    None
  } else {
    guard @threads.Series::from_key(series) is Some(series) else {
      raise NotCovered("threads of the series `\{series}`")
    }
    Some(series)
  }
  let designation = match field(fields, "designation") {
    None => None
    Some(String(text)) => {
      if self.names_parameter(text) {
        raise NotCovered("a thread size made of parameters")
      }
      Some(text)
    }
    Some(_) =>
      raise Invalid("damaged design: `designation` is not a thread's name")
  }
  if series is None && designation is None {
    raise NotCovered("a thread of an older design")
  }
  let starts = match field(fields, "starts") {
    None => 1
    Some(json) =>
      match whole(Some(json)) {
        Some(n) if n <= 1000000UL => n.to_int()
        _ => raise Invalid("damaged design: `starts` is no number of starts")
      }
  }
  {
    series,
    designation,
    class: text_in(fields, "class"),
    hand: f.text("hand", "right"),
    starts,
    modeled,
    as_drawn: is_on(fields, "face_as_drawn"),
    tip,
    angle: given("chamfer_angle", Angle),
    depth: given("chamfer_depth", Length),
    cone_tip: is_on(fields, "cone_tip"),
    offset,
    clearance,
    length,
    up_to,
    from: if field(fields, "from") is None {
      None
    } else {
      Some(vector_in(fields, "from"))
    },
    to_bottom,
    by_drill: is_on(fields, "old_auto_size"),
  }
}

///|
/// Whether a thread's designation is an expression and no size.
fn Run::names_parameter(_ : Run, text : String) -> Bool {
  // No designation of the families read here has quotes, brackets or a sum in it.
  text.iter().any(c => c is ('"' | '\'' | '(' | '[' | '+' | '*' | '{')) ||
  (!(text.trim().to_owned() is "") && !text.iter().any(c => c.is_ascii_digit()))
}

///|
/// The round wall a point picks (`cylinder_face_at`), with the rest of it that a cut has left
/// in pieces (`pieces_span`).
fn Run::thread_wall(
  self : Run,
  f : Feature,
  target : String?,
  p : @values.Vec3,
  name : String,
) -> (Int32, Barrel) raise Failure {
  let (body, face) = if name != "" {
    let picked = self.picked_faces(f, "Thread", target, [p], [name])
    if self.bodies[picked.body].component != f.component {
      raise NotCovered("a thread on a body of another component")
    }
    (picked.body, picked.faces[0])
  } else {
    let mut best : (Double, Int32, Int32)? = None
    // The component's own bodies first; the others when none of those is there, in their own
    // space: the original does not place them for a Thread.
    for own in [true, false] {
      if best is Some(_) {
        break
      }
      for i, body in self.bodies {
        if (body.component == f.component) != own ||
          (target is Some(target) && target != body.name) {
          continue
        }
        guard body.shape.brep is Some(brep) else {
          raise NotCovered("`\{body.name}`, which this step works on,")
        }
        let size = exact_box(brep).size()
        for k, d in face_distances(brep, p) {
          if d <= size * 0.05 && (best is None || (best is Some(b) && d < b.0)) {
            best = Some((d, i, k))
          }
        }
      }
    }
    guard best is Some((d, i, k)) else {
      if self.unsure {
        raise NotCovered("what it needs from an earlier step")
      }
      raise Invalid("no cylindrical face there to thread")
    }
    let brep = self.bodies[i].shape.brep.unwrap()
    let size = exact_box(brep).size()
    // Whatever else is about as near may be meant.
    let round = brep.faces[k].surface is Cylinder(..)
    for j, away in face_distances(brep, p) {
      if away <= d + fmax(size * 1.0e-3, 1.0e-3) &&
        (brep.faces[j].surface is Cylinder(..)) != round {
        raise NotCovered("a thread picked at the end of its wall")
      }
    }
    if !round {
      if d <= 1.0e-6 && flat_side(brep.faces[k].surface) is Some(_) {
        raise Invalid(
          "Thread needs the round wall of a hole or shaft; for a threaded hole in this face, use Hole with a thread.",
        )
      }
      raise Invalid("no cylindrical face there to thread")
    }
    (i, k)
  }
  guard self.bodies[body].shape.brep is Some(brep) else {
    raise NotCovered("`\{self.bodies[body].name}`, which this step works on,")
  }
  guard self.barrel(self.bodies[body].shape, brep, face) is Some(wall) else {
    raise Invalid(
      if flat_side(brep.faces[face].surface) is Some(_) {
        "Thread needs the round wall of a hole or shaft; for a threaded hole in this face, use Hole with a thread."
      } else {
        "no cylindrical face there to thread"
      },
    )
  }
  (body, wall)
}

///|
/// The wall face `face` is on: its pieces that touch, and those beyond a gap that is clear.
fn Run::barrel(
  self : Run,
  shape : Shape,
  brep : @brep.Brep,
  face : Int32,
) -> Barrel? raise Failure {
  let facing = BoneBody::of(brep)
  let round = (i : Int32) => {
    guard brep.faces[i].surface is Cylinder(frame~, radius~) &&
      @geom.directed_unit(frame.x_axis.cross(frame.y_axis)) is Some(axis) &&
      facing.forward[i] is Some(out) else {
      return None
    }
    let back = axis.x + axis.y * 1.0e-3 + axis.z * 1.0e-6 < 0.0
    Some((frame.origin, if back { -axis } else { axis }, radius, out))
  }
  guard round(face) is Some((origin, axis, radius, out)) else { return None }
  let near = 1.0e-5
  let mut spans : Array[(Double, Double, Array[Int32])] = []
  for i in 0..<brep.faces.length() {
    guard round(i) is Some((o, a, r, side)) &&
      side == out &&
      (r - radius).abs() <= near &&
      a.cross(axis).len() <= 1.0e-9 else {
      continue
    }
    let off = o - origin
    if (off - axis.scale(off.dot(axis))).len() > near {
      continue
    }
    let (lo, hi) = face_extent(brep, i, origin, axis)
    spans.push((lo, hi, [i]))
  }
  stable_sort(spans, (a, b) => a.0.compare(b.0))
  let joined : Array[(Double, Double, Array[Int32])] = []
  for s in spans {
    if joined.last() is Some(last) && s.0 <= last.1 + 1.0e-6 {
      joined[joined.length() - 1] = (
        last.0,
        fmax(last.1, s.1),
        [..last.2, ..s.2],
      )
    } else {
      joined.push(s)
    }
  }
  spans = joined
  guard spans.search_by(s => s.2.contains(face)) is Some(k) else { return None }
  let part = (from : Int32, to : Int32) => Barrel::{
    origin,
    axis,
    radius,
    lo: spans[from].0,
    hi: spans[to].1,
    internal: !out,
    faces: [ for i in from..<=to => spans[i].2 ].flatten(),
  }
  let mut first = k
  let mut last = k
  let clear = (i : Int32) => {
    self.gap_is_clear(shape, brep, part(k, k), spans[i].1, spans[i + 1].0)
  }
  while first > 0 && clear(first - 1) {
    first -= 1
  }
  while last + 1 < spans.length() && clear(last) {
    last += 1
  }
  Some(part(first, last))
}

///|
/// Whether a gap between two pieces of a wall belongs to the one hole or shaft: nothing stands
/// in the hole there; nothing sticks out of the shaft and its core goes on.
fn Run::gap_is_clear(
  self : Run,
  shape : Shape,
  brep : @brep.Brep,
  wall : Barrel,
  from : Double,
  to : Double,
) -> Bool raise Failure {
  let near = fmin(1.0e-6, 0.25 * (to - from))
  let (a, b) = (from + near, to - near)
  if !(b > a) {
    return true
  }
  let r = wall.radius
  let size = exact_box(brep).size()
  let e = fmin(fmax(r * 1.0e-3, size * 1.0e-5), r * 0.25)
  let ring = (r_in : Double, r_out : Double) => {
    self.ring_of(shape, brep, wall, (r_in, r_out), (a, b))
  }
  if wall.internal {
    return ring(0.0, r - e) is None
  }
  if ring(r + e, r + fmax(r * 0.25, 0.5)) is Some(_) {
    return false
  }
  guard ring(0.0, r - e) is Some(core) else { return false }
  let lumps = @boolean.lumps(core) catch {
    _ => raise NotCovered("a thread on a wall in pieces")
  }
  lumps
  .iter()
  .any(lump => {
    let ends_at = (at : Double) => {
      lump.brep.faces
      .iter()
      .any(face => {
        match flat_side(face.surface) {
          Some((p, n)) =>
            n.cross(wall.axis).len() <= 1.0e-9 &&
            (wall.along(p) - at).abs() <= 1.0e-6
          None => false
        }
      })
    }
    ends_at(a) && ends_at(b)
  })
}

///|
/// What a body has between two radii about a wall's axis, over a stretch of it
/// (`material_in_ring`).
fn Run::ring_of(
  self : Run,
  shape : Shape,
  brep : @brep.Brep,
  wall : Barrel,
  radii : (Double, Double),
  span : (Double, Double),
) -> @brep.Brep? raise Failure {
  let (r_in, r_out) = radii
  let (from, to) = span
  let key = "ring|\{shape.revision}|\{vec_key(wall.origin)}|\{vec_key(wall.axis)}|\{bits(r_in)}|\{bits(r_out)}|\{bits(from)}|\{bits(to)}"
  self.one(key, () => {
    guard @geom.plane_from_normal(
        wall.origin + wall.axis.scale(from),
        wall.axis,
      )
      is Some(plane) else {
      raise Failure::Kernel("ring axis")
    }
    let circle = (r : Double) => {
      @values.Loop2::circle(@values.vec2_zero, r, start=@primitives.SEAM_ANGLE)
    }
    let region : @values.Region2 = {
      outer: circle(r_out),
      holes: if r_in > 0.0 {
        [circle(r_in).reversed()]
      } else {
        []
      },
    }
    let made = @extrude.extrude_region(plane, region, 0.0, to - from) catch {
      Invalid(m) | Failed(m) => raise Failure::Kernel(m)
    }
    match boolean_brep(brep, made.brep, Intersect) {
      Some((brep, _)) =>
        Shape::new(Some(brep), made_names(brep.faces.map(_ => []), 0UL))
      None => nothing
    }
  }).brep
}

///|
/// Where a round face lies along a direction: as far as its edges go.
fn face_extent(
  brep : @brep.Brep,
  face : Int32,
  origin : @values.Vec3,
  d : @values.Vec3,
) -> (Double, Double) raise Failure {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let add = (p : @values.Vec3) => {
    let t = (p - origin).dot(d)
    lo = fmin(lo, t)
    hi = fmax(hi, t)
  }
  for l in brep.faces[face].loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      let edge = brep.edges[u.edge]
      match edge.curve {
        Circle(frame~, ..) if frame.x_axis.dot(d).abs() < 1.0e-9 &&
          frame.y_axis.dot(d).abs() < 1.0e-9 => add(frame.origin)
        _ => turning_points(edge, d, add)
      }
    }
  }
  if !(hi > lo) {
    raise NotCovered("a thread on a wall like this")
  }
  (lo, hi)
}

///|
/// What lies past the ends of a wall (`FaceEnds`).
priv struct WallEnds {
  run : Run
  shape : Shape
  brep : @brep.Brep
  wall : Barrel
  /// The radii the groove cuts and those it cuts beyond the wall.
  band : (Double, Double)
  beyond : (Double, Double)
  pitch : Double
  free : Array[Bool?]
}

///|
/// Whether a body has material between two radii about the wall's axis, over a stretch of it
/// (`material_in_ring`).
fn WallEnds::material(
  self : WallEnds,
  r_in : Double,
  r_out : Double,
  from : Double,
  to : Double,
) -> Bool raise Failure {
  self.run.ring_of(self.shape, self.brep, self.wall, (r_in, r_out), (from, to))
  is Some(_)
}

///|
/// Nothing steps out past this end, and nothing goes on there within the groove's radii.
fn WallEnds::is_free(self : WallEnds, side : Int32) -> Bool raise Failure {
  if self.free[side] is Some(free) {
    return free
  }
  let p = self.pitch
  let past = (from : Double, to : Double) => {
    if side == 0 {
      (self.wall.lo - to, self.wall.lo - from)
    } else {
      (self.wall.hi + from, self.wall.hi + to)
    }
  }
  let e = p * 1.0e-3
  let (a, b) = past(e, 1.5 * p)
  let stepped_out = self.beyond.1 - self.beyond.0 > 2.0 * e &&
    self.material(self.beyond.0 + e, self.beyond.1 - e, a, b)
  let (a, b) = past(p, 1.5 * p)
  let free = !stepped_out &&
    !self.material(self.band.0 + e, self.band.1 - e, a, b)
  self.free[side] = Some(free)
  free
}

///|
/// Whether the shoulder at a closed end stays beyond the plane of that end, and doesn't rise back
/// along the wall (`clear_of_end_plane`).
fn WallEnds::clear_of_end_plane(
  self : WallEnds,
  side : Int32,
) -> Bool raise Failure {
  let p = self.pitch
  let e = p * 1.0e-3
  guard self.beyond.1 - self.beyond.0 > 2.0 * e else { return true }
  let (a, b) = if side == 0 {
    (self.wall.lo + e, self.wall.lo + p)
  } else {
    (self.wall.hi - p, self.wall.hi - e)
  }
  !self.material(self.beyond.0 + e, self.beyond.1 - e, a, b)
}

///|
/// The end a thread of limited length starts at (`start_side`).
fn WallEnds::start_side(
  self : WallEnds,
  from : Double?,
  at : Double,
) -> Int32 raise Failure {
  let (lo, hi) = (self.wall.lo, self.wall.hi)
  if from is Some(s) {
    let (a, b) = ((s - lo).abs(), (hi - s).abs())
    if a == b {
      raise Invalid("`from` is as near one end of the face as the other")
    }
    return if a < b { 0 } else { 1 }
  }
  match (self.is_free(0), self.is_free(1)) {
    (true, false) => return 0
    (false, true) => return 1
    _ => ()
  }
  let third = (hi - lo) / 3.0
  if at - lo <= third {
    0
  } else if hi - at <= third {
    1
  } else {
    let alike = if self.is_free(0) {
      "both ends of the face are free"
    } else {
      "material goes on past both ends of the face"
    }
    raise Invalid(
      "\{alike}: say which end the thread starts from (`from`, a point near that end)",
    )
  }
}

///|
/// The coarse metric sizes and tap drills an automatic size was picked from before format 77
/// (`fit_saved_metric` of `crates/doc/src/thread_forms.rs`).
let saved_metric : Array[(Double, Double)] = [
  (1.6, 1.25),
  (2.0, 1.6),
  (2.5, 2.1),
  (3.0, 2.5),
  (4.0, 3.3),
  (5.0, 4.2),
  (6.0, 5.0),
  (8.0, 6.8),
  (10.0, 8.5),
  (12.0, 10.3),
  (14.0, 12.0),
  (16.0, 14.0),
  (18.0, 15.5),
  (20.0, 17.5),
  (22.0, 19.5),
  (24.0, 21.0),
  (27.0, 24.0),
  (30.0, 26.5),
  (36.0, 32.0),
  (42.0, 37.5),
  (48.0, 43.0),
  (56.0, 50.5),
]

///|
fn fit_saved_metric(
  diameter : Double,
  internal : Bool,
  by_drill : Bool,
) -> @threads.Thread? raise @threads.Unread {
  if !diameter.is_finite() || diameter <= 0.0 {
    return None
  }
  if internal && !by_drill {
    for size in saved_metric {
      if (size.0 - diameter).abs() <= 0.01 * diameter + 0.03 {
        return Some(@threads.read("M\{size.0}"))
      }
    }
  }
  let mut best : (Double, Double)? = None
  for size in saved_metric {
    let off = ((if internal { size.1 } else { size.0 }) - diameter).abs()
    if !(best is Some(b) && b.0 <= off) {
      best = Some((off, size.0))
    }
  }
  match best {
    Some((off, major)) if off <= 0.15 * diameter =>
      Some(@threads.read("M\{major}"))
    _ => None
  }
}

///|
/// The thread itself: the one named, or the size of its series that fits the wall.
fn ThreadAsk::thread(
  self : ThreadAsk,
  wall : Barrel,
) -> (@threads.Thread, String?, Bool, Int32) raise Failure {
  let dia = wall.radius * 2.0
  let place = if wall.internal { "hole" } else { "shaft" }
  let read = match self.designation {
    Some(text) => @threads.read(text) catch { e => raise thread_failure(e) }
    None => {
      let series = self.series.unwrap_or(Coarse)
      let found = try {
        if self.as_drawn && series is Coarse {
          fit_saved_metric(dia, wall.internal, self.by_drill)
        } else {
          @threads.fit(
            series,
            dia,
            internal=wall.internal,
            by_drill=self.by_drill,
          )
        }
      } catch {
        e => raise thread_failure(e)
      }
      guard found is Some(found) else {
        raise Invalid(
          "no \{series.name()} thread fits a \{fixed(dia, 2)} mm \{place}",
        )
      }
      found
    }
  }
  let text = self.designation.map_or(read.designation, t => t.trim().to_owned())
  if self.series is Some(series) &&
    series.is_metric() != read.series.is_metric() {
    let word = (metric : Bool) => if metric { "metric" } else { "unified" }
    raise Invalid(
      "`\{text}` is a \{word(read.series.is_metric())} designation, not \{word(series.is_metric())}: it is a \{read.series.name()} thread, not \{series.name()}",
    )
  }
  let class = match (self.class, read.class) {
    (Some(given), Some(written)) if given != written =>
      raise Invalid("`\{text}` writes class \{written}, not \{given}")
    (Some(given), _) => Some(given)
    (None, written) => written
  }
  if class is Some(class) {
    read.check_class(class, internal=wall.internal) catch {
      e => raise thread_failure(e)
    }
  }
  let left = match (self.hand, read.left_hand) {
    ("both", true) =>
      raise Invalid(
        "`\{text}` is a left-hand thread: its hand is left, not both",
      )
    ("both", false) =>
      if self.modeled {
        raise NotCovered("a modelled thread of both hands")
      } else {
        false
      }
    (_, true) | ("left", _) => true
    _ => false
  }
  let given = if self.starts > 1 { self.starts } else { 1 }
  let starts = if read.starts <= 1 {
    given
  } else if given == 1 || given == read.starts {
    read.starts
  } else {
    raise Invalid("`\{text}` has \{read.starts} start(s), not \{given}")
  }
  if starts > 8 {
    raise Invalid("a thread has 1 to 8 starts")
  }
  (read, class, left, starts)
}

///|
/// The message for a wall the thread does not fit.
fn ThreadAsk::misfit(
  self : ThreadAsk,
  wall : Barrel,
  thread : @threads.Thread,
  groove : @threads.Groove,
) -> Failure {
  let dia = wall.radius * 2.0
  let other = other_size(thread, dia, wall.internal)
  let basic = groove.basic_depth
  let (r_lo, r_hi) = if wall.internal {
    (groove.crest_r, groove.root_r)
  } else {
    (groove.root_r, groove.crest_r)
  }
  let thin = dia / 2.0 >= r_lo - basic && dia / 2.0 < r_hi
  let m = thread.designation
  if self.modeled && !wall.internal && thin {
    let alt = other.map_or("", a => ", or thread this shaft \{a}")
    return Invalid(
      "this \{show_mm(dia)} mm shaft is too thin for a modelled \{m} thread: it would cut \{fixed(fmax(dia / 2.0 - r_lo, 0.0), 2)} mm of the thread's \{fixed(basic, 2)} mm depth; make the shaft \{show_mm(thread.major)} mm for \{m}\{alt}",
    )
  }
  let text = self.designation.map_or(m, t => t.trim().to_owned())
  no_fit(text, thread, dia, wall.internal)
}

///|
/// The size of the thread's series that fits a wall `dia` wide, where it is another one.
fn other_size(
  thread : @threads.Thread,
  dia : Double,
  internal : Bool,
) -> String? {
  // Where the size that fits can't be told, only that this one doesn't is said.
  let other = @threads.fit(thread.series, dia, internal~, by_drill=false) catch {
    _ => None
  }
  match other {
    Some(t) if t.designation != thread.designation => Some(t.designation)
    _ => None
  }
}

///|
fn no_fit(
  text : String,
  thread : @threads.Thread,
  dia : Double,
  internal : Bool,
) -> Failure {
  let place = if internal { "hole" } else { "shaft" }
  let takes = other_size(thread, dia, internal).map_or("", a => {
    "; this \{place} takes \{a}"
  })
  Invalid(
    "an \{text} thread does not fit a \{fixed(dia, 2)} mm \{place}\{takes}",
  )
}

///|
/// The thread on the wall at `p` (`thread_on_in`).
fn Run::thread_on(
  self : Run,
  f : Feature,
  target : String?,
  p : @values.Vec3,
  name : String,
  ask : ThreadAsk,
) -> ThreadOn raise Failure {
  let (body, wall) = self.thread_wall(f, target, p, name)
  let shape = self.bodies[body].shape
  guard shape.brep is Some(brep) else {
    raise NotCovered("`\{self.bodies[body].name}`, which this step works on,")
  }
  let (thread, class, left, starts) = ask.thread(wall)
  let internal = wall.internal
  let basic = thread.groove(internal~)
  let groove = if ask.modeled && !ask.as_drawn {
    thread.modelled_groove(internal~, class) catch {
      e => raise thread_failure(e)
    }
  } else {
    basic
  }
  let shift = if internal { ask.clearance } else { -ask.clearance }
  let groove = if ask.clearance > 0.0 {
    let deep = groove.basic_depth
    if ask.clearance >= deep {
      raise Invalid(
        "a clearance of \{show_mm(ask.clearance)} mm is as deep as this thread's teeth (\{show_mm(deep)} mm): nothing would be left to engage; give less than \{show_mm(deep)} mm",
      )
    }
    groove.moved(shift)
  } else {
    groove
  }
  let fits = thread.fits(internal~, wall.radius * 2.0) catch {
    e => raise thread_failure(e)
  }
  if !fits {
    raise ask.misfit(wall, thread, groove)
  }
  // A hole with no wall left to cut the groove into is first narrowed to the thread's size
  // (`narrowed_bore`).
  let cut_r = if ask.modeled &&
    ask.as_drawn &&
    !(internal && !(groove.root_r - wall.radius >= groove.basic_depth / 4.0)) {
    wall.radius
  } else {
    groove.crest_r
  }
  let pitch = thread.pitch
  let sized = if ask.modeled { cut_r } else { wall.radius }
  let r = wall.radius
  let (r_lo, r_hi) = if internal {
    (groove.crest_r, groove.root_r)
  } else {
    (groove.root_r, groove.crest_r)
  }
  let least = fmin(fmin(r, r_lo), sized)
  let most = fmax(fmax(r, r_hi), sized)
  let ends : WallEnds = {
    run: self,
    shape,
    brep,
    wall,
    band: (least, most),
    beyond: if internal {
      (fmax(least - groove.reach(), 0.0), r)
    } else {
      (r, most + groove.reach())
    },
    pitch,
    free: [None, None],
  }
  let (lo, hi) = (wall.lo, wall.hi)
  let offset = ask.offset
  let hair = pitch * 1.0e-3
  if offset > 0.0 && offset >= hi - lo - hair {
    raise Invalid(
      "the thread's offset (\{show_mm(offset)} mm) is as long as the face (\{show_mm(hi - lo)} mm) or longer: it leaves nothing to thread",
    )
  }
  let start_of = (side : Int32) => {
    if side == 0 {
      lo + offset
    } else {
      hi - offset
    }
  }
  let span = (side : Int32, to : Double) => {
    let s = start_of(side)
    let (a, b) = if side == 0 { (s, fmin(to, hi)) } else { (fmax(to, lo), s) }
    if !(b - a > hair) {
      raise Failure::Invalid(
        if offset > 0.0 {
          "the thread's limit is not along the face past its offset from the end it starts at"
        } else {
          "the thread's limit is not along the face from the end it starts at"
        },
      )
    }
    (a, b)
  }
  let from = ask.from.map(q => wall.along(q))
  let nearer = () => {
    match from {
      Some(q) if (q - lo).abs() > (hi - q).abs() => 1
      _ => 0
    }
  }
  let start_side = () => ends.start_side(from, wall.along(p))
  let (start, end, side) = match (ask.length, ask.up_to) {
    (Some(l), _) => {
      if !(l > 0.0) {
        raise Invalid("thread length must be positive")
      }
      if offset <= 0.0 && l >= hi - lo - hair {
        (lo, hi, nearer())
      } else {
        let side = start_side()
        let to = if side == 0 {
          let to = start_of(0) + l
          if offset > 0.0 && to >= hi - hair {
            hi
          } else {
            to
          }
        } else {
          let to = start_of(1) - l
          if offset > 0.0 && to <= lo + hair {
            lo
          } else {
            to
          }
        }
        let (a, b) = span(side, to)
        (a, b, side)
      }
    }
    (None, Some(limit)) => {
      let to = match limit {
        UpToPoint(q) => wall.along(q)
        UpToPlane(o, n) => {
          let k = n.dot(wall.axis)
          if k.abs() < 1.0e-9 {
            raise Invalid(
              "the plane the thread runs up to is parallel to its axis",
            )
          }
          n.dot(o - wall.origin) / k
        }
      }
      let side = start_side()
      let (a, b) = span(side, to)
      (a, b, side)
    }
    (None, None) =>
      if offset > 0.0 {
        let side = start_side()
        let (a, b) = span(side, if side == 0 { hi } else { lo })
        (a, b, side)
      } else {
        (lo, hi, nearer())
      }
  }
  let kind = (at : Double, side : Int32) => {
    let gap = if side == 0 { at - lo } else { hi - at }
    if !(ask.modeled || ask.tip != "none") || gap >= pitch / 2.0 {
      InsideEnd
    } else if !ends.is_free(side) {
      if ask.modeled &&
        gap < hair &&
        (!internal || ask.to_bottom) &&
        ends.clear_of_end_plane(side) {
        ShoulderEnd
      } else {
        ClosedEnd
      }
    } else if gap < hair {
      FreeEnd
    } else {
      InsideEnd
    }
  }
  let kinds = (kind(start, 0), kind(end, 1))
  {
    body,
    wall,
    thread,
    groove,
    class,
    left,
    starts,
    start,
    end,
    ends: kinds,
    side,
    shift,
    cut_r,
    rises: ask.modeled &&
    (
      (kinds.0 == ClosedEnd && !ends.clear_of_end_plane(0)) ||
      (kinds.1 == ClosedEnd && !ends.clear_of_end_plane(1))
    ),
  }
}
