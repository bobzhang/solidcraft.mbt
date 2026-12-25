// Joint plates: a plate laid over the frame members meeting at a joint, a second one under them when both
// sides are plated, and packers under the members whose faces stop short of a plate. Ported from
// `crates/doc/src/joint_plate.rs`; the layout is `frame`'s (`joint_plate.mbt`). What the layout says of itself
// (`checks`) isn't shown: only the app's own Joint Plate Checks command asks for it.

///|
/// Most joints one feature plates.
const MAX_JOINTS : Int32 = 64

///|
/// Most pieces one member's packer on one side may come in: each has a body-name slot.
const PACKER_PIECES : Int32 = 8

///|
/// The body-name slots each joint keeps: its near plate, its far plate, then for each side and each of its
/// members `PACKER_PIECES` packer pieces.
const JOINT_SLOTS : Int32 = 98

///|
/// How far apart a flat outline's pieces may end and still close it (`EXTRUDE_TOLERANCE`).
const FLAT_TOLERANCE : Double = 1.0e-7

///|
/// A member at a joint: its line in the feature's component, its body, its section and whether its frame or a
/// trim still holds the body as it is.
priv struct JoinedMember {
  line : (@values.Vec3, @values.Vec3)
  body : @brep.Brep
  section : (Double, Double, Double)
  unchanged : Bool
}

///|
/// A joint plate's member; `None` when its feature, line or body is gone (`member`). `lines` keeps each frame's
/// lines once worked out.
fn Run::joined_member(
  self : Run,
  f : Feature,
  id : UInt64,
  line : String,
  lines : Map[UInt64, Array[@frame.Member]],
) -> JoinedMember? raise Failure {
  guard self.document.feature(id) is Some(source) &&
    source.kind == "frame_member" else {
    return None
  }
  if self.frames_left.contains(id) {
    raise NotCovered("a joint plate on a frame that can't be rebuilt yet")
  }
  let record = self.frame_members.search_by(r => {
    r.feature == id && r.line == line
  })
  let name = match record {
    Some(i) => self.frame_members[i].body
    None =>
      match self.frame_paths.search_by(r => r.feature == id && r.line == line) {
        Some(i) => self.frame_paths[i].body
        None => return None
      }
  }
  guard self.find(name) is Some(at) && self.bodies[at].feature == id else {
    return None
  }
  let body = self.bodies[at]
  if source.component != f.component || body.component != f.component {
    raise Invalid(
      "not supported yet: a joint plate on members of another component",
    )
  }
  let hollow = () => {
    Failure::Invalid(
      "not supported yet: a joint plate takes rectangular hollow sections",
    )
  }
  guard source.fields.get("profile")
    is Some(Object({ "source": String("library"), "profile"? : spec, .. })) else {
    raise hollow()
  }
  guard self.library_profile(spec).0.filled()
    is RectTube(width~, height~, outer_radius=Some(outer), ..) else {
    raise hollow()
  }
  let all = match lines.get(id) {
    Some(all) => all
    None => {
      let grouped = list_in(source.fields, "groups")
      let groups = if grouped.is_empty() {
        [self.member_group(source.fields)]
      } else {
        grouped.map(g => {
          guard g is Object(g) else { raise bad_frame("a frame's `groups`") }
          self.member_group(g)
        })
      }
      let all = self.frame_members(source, groups).0
      lines[id] = all
      all
    }
  }
  guard all.search_by(m => m.id == line) is Some(i) else { return None }
  if !body.missing().is_empty() {
    raise NotCovered("a joint plate on a member that lacks a step")
  }
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("a joint plate on a member without a solid")
  }
  let unchanged = match record {
    Some(i) =>
      self.frame_members[i].built is Some(built) && physical_equal(built, brep)
    None => false
  }
  Some({
    line: (all[i].a, all[i].b),
    body: brep,
    section: (width, height, outer),
    unchanged,
  })
}

///|
/// The plane of the face the plate lies on, its normal out of the member: the plate's side.
fn Run::joint_face(
  self : Run,
  f : Feature,
  plane : Json?,
) -> @values.Plane raise Failure {
  guard plane is Some(Object(fields)) &&
    text_in(fields, "type") is Some("face") &&
    fields.get("anchor") is Some(Object(anchor)) &&
    anchor.get("target") is Some(Object(target)) &&
    text_in(target, "body") is Some(name) &&
    self.find(name) is Some(at) &&
    self.line_of_body(self.bodies[at].feature, name) is Some(_) else {
    raise Invalid("a joint plate needs a planar face picked on a frame member")
  }
  let body = self.bodies[at]
  if !body.missing().is_empty() {
    raise NotCovered("a joint plate on a member that lacks a step")
  }
  guard self.supported_faces(f, fields, name, "", one=true) is [hit, ..] &&
    flat_side(hit.face.surface) is Some((p, m)) &&
    looks_out(hit.brep, hit.face) is Some(forward) else {
    raise Invalid("attached face no longer has an exact planar source")
  }
  let saved = stored_plane(fields.get("plane"))
  let n = if forward { m } else { -m }
  let (x, y) = self.support_axes(f, anchor, target, body, hit, saved, p, n)
  { origin: hit.by.point(p), x, y, }
}

///|
/// The layout of one joint; `Err` when a member is gone or the lines don't meet at one point, with the reason
/// when that is it.
fn Run::joint_laid_out(
  self : Run,
  f : Feature,
  joint : Map[String, Json],
  members : Array[(Map[String, Json], UInt64, String)],
  settings : @frame.JointSettings,
  reach : Double,
  refusal : String,
  lines : Map[UInt64, Array[@frame.Member]],
) -> Result[(@frame.JointLayout, JointDoubts), String] raise Failure {
  // The members before the face: a member gone fails the joint by name.
  let found = []
  let moved = []
  for m in members {
    let (fields, id, line) = m
    guard self.joined_member(f, id, line, lines) is Some(member_) else {
      return Err("")
    }
    if !member_.unchanged {
      moved.push(line)
    }
    // A fitted reach replaces the measured one, which must still be valid.
    let reach = if settings.fit_holes is Some(_) {
      @frame.MAX_JOINT_REACH
    } else if field(fields, "reach") is Some(_) {
      self.joint_length(fields, "reach", true, refusal)
    } else {
      reach
    }
    found.push((member_, reach))
  }
  let face = self.joint_face(f, joint.get("plane"))
  let (frame, axes) = try {
    let frame = @frame.joint_frame(face, found.map(m => m.0.line))
    let axes = []
    for m in found {
      axes.push(@frame.joint_axes(frame, m.0.line))
    }
    (frame, axes)
  } catch {
    @frame.FrameError::Invalid(why) if @frame.is_unmet(why) => return Err(why)
    e => raise frame_failure(e)
  }
  let bodies = []
  let shaken : Array[Array[@frame.JointBody]] = box_shakes.map(_ => [])
  for i, a in axes {
    let (member_, reach) = found[i]
    let at = a.frame
    let (x, y, n, o) = (at.x, at.y, at.normal(), at.origin)
    let to_world : Placement = {
      columns: [
        [x.x, x.y, x.z, 0.0],
        [y.x, y.y, y.z, 0.0],
        [n.x, n.y, n.z, 0.0],
        [o.x, o.y, o.z, 1.0],
      ],
    }
    guard to_world.inverse() is Some(to_local) else {
      raise Invalid("a joint frame that is not orthonormal")
    }
    // Along the axes the box is moved, not the body. The original's sizes are whole there where ours are off by
    // rounding alone, and where they lie equally deep or end just at a limit that decides.
    let turned = to_local.box_along_axes(member_.body)
    let box = match turned {
      Some(box) => box
      None => exact_box(moved_brep(member_.body, to_local))
    }
    let whole = (at : @values.Vec3) => {
      @values.vec3(
        if turned is Some(_) {
          whole_length(at.x)
        } else {
          at.x
        },
        if turned is Some(_) {
          whole_length(at.y)
        } else {
          at.y
        },
        if along_axis(n) {
          whole_length(at.z)
        } else {
          at.z
        },
      )
    }
    let box : Box = { lo: whole(box.lo), hi: whole(box.hi), }
    let (width, height, outer_radius) = member_.section
    let body : @frame.JointBody = {
      lo: box.lo,
      hi: box.hi,
      width,
      height,
      outer_radius,
      reach,
    }
    bodies.push(body)
    // How each number may move by rounding: along and across a slanted member, and up from a slanted plate.
    let slant = if turned is Some(_) { 0.0 } else { ROUNDING }
    let up = if along_axis(n) { 0.0 } else { ROUNDING * (i + 1).to_double() }
    let k = slant * (i + 1).to_double()
    for j, way in box_shakes {
      let (x, low, high, z) = way
      shaken[j].push({
        ..body,
        lo: box.lo + @values.vec3(-x * slant, low * k, z * up),
        hi: box.hi + @values.vec3(x * slant, high * k, z * up),
      })
    }
  }
  let layout = @frame.joint_layout(frame, axes, bodies, settings) catch {
    // Measured off its line's frame because it was moved, not because it was turned.
    Invalid(why) if why == @frame.OFF_SQUARE && !moved.is_empty() =>
      raise Failure::Invalid(
        "not supported yet: a frame member moved after it was made (\{moved.join(", ")})",
      )
    e => raise frame_failure(e)
  }
  Ok((layout, joint_doubts(layout, frame, axes, shaken, settings)))
}

///|
/// What rounding decides in `layout`: whether its plates, and which members' packers. `shaken` holds the
/// members' boxes with each number that rounding may move moved a little, in each of `box_shakes`.
fn joint_doubts(
  layout : @frame.JointLayout,
  frame : @values.Plane,
  axes : Array[@frame.JointAxes],
  shaken : Array[Array[@frame.JointBody]],
  settings : @frame.JointSettings,
) -> JointDoubts {
  let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-3
  let area = (r : @values.Region2) => {
    r.holes.fold(init=r.outer.signed_area().abs(), (a, h) => {
      a - h.signed_area().abs()
    })
  }
  let filled = (packers : Array[@frame.JointPacker], on : Int32) => {
    packers
    .filter(p => p.on == on)
    .fold(init=0.0, (a, p) => p.pieces.fold(init=a, (a, r) => a + area(r)))
  }
  let doubts : JointDoubts = { plates: false, packers: Set([]), }
  for bodies in shaken {
    let other = @frame.joint_layout(frame, axes, bodies, settings) catch {
      _ => return { plates: true, packers: Set([]), }
    }
    let same = layout.plates.length() == other.plates.length() &&
      layout.circles.length() == other.circles.length() &&
      layout.plates
      .mapi((i, p) => near(area(p.region), area(other.plates[i].region)))
      .all(x => x)
    if !same {
      return { plates: true, packers: Set([]), }
    }
    for
      far, pair in [
        (layout.packers, other.packers),
        (layout.far_packers, other.far_packers),
      ] {
      for on in 0..<axes.length() {
        if !near(filled(pair.0, on), filled(pair.1, on)) {
          doubts.packers.insert((far, on))
        }
      }
    }
  }
  doubts
}

///|
/// What of a joint hangs on rounding: its plates, or packers by their side and member.
priv struct JointDoubts {
  plates : Bool
  packers : Set[(Int32, Int32)]
}

///|
/// How far a joint's measured numbers are moved, in mm, to see whether rounding decides anything: well over
/// what rounding moves them by, and well under any size.
const ROUNDING : Double = 1.0e-10

///|
/// The ways the measured boxes are shaken: longer or shorter, their two sides each way, and up or down.
let box_shakes : Array[(Double, Double, Double, Double)] = [
  (1.0, -1.0, 1.0, 1.0),
  (-1.0, 1.0, -1.0, -1.0),
  (1.0, 1.0, 1.0, -1.0),
  (-1.0, -1.0, -1.0, 1.0),
]

///|
const PLATE_HANGS_ON_ROUNDING : String = "It may differ: the joint's sizes lie just at a limit, and rounding decides how far the plate reaches or where its holes go."

///|
const PACKER_HANGS_ON_ROUNDING : String = "It may differ: two members lie equally deep under the plate, and rounding decides whose packer fills the place they share."

///|
/// A length without what rounding put it off one of at most six decimals.
fn whole_length(x : Double) -> Double {
  let near = @values.round_half_away(x * 1.0e6) / 1.0e6
  if (x - near).abs() < 1.0e-9 {
    near
  } else {
    x
  }
}

///|
/// Whether a unit vector is one of the axes, or against it: to the last bit, or up Z but for rounding. (Of the
/// joints run through SolidCraft itself, equally deep members lay equally deep to the last bit in those only.)
fn along_axis(n : @values.Vec3) -> Bool {
  let parts = [n.x.abs(), n.y.abs(), n.z.abs()]
  (
    parts.filter(x => x == 1.0).length() == 1 &&
    parts.filter(x => x == 0.0).length() == 2
  ) ||
  (
    (parts[2] - 1.0).abs() <= 1.0e-15 &&
    parts[0] <= 1.0e-15 &&
    parts[1] <= 1.0e-15
  )
}

///|
/// The box of `brep` moved by a motion that only swaps and turns the axes: that of `brep`, moved; `None` for
/// any other motion (`is_axis_aligned` and `transform_aabb` of `crates/kernel-solidcore/src/placement.rs`).
fn Placement::box_along_axes(
  self : Placement,
  brep : @brep.Brep,
) -> Box? raise Failure {
  guard self.columns is [a, b, c, t] &&
    a.length() == 4 &&
    b.length() == 4 &&
    c.length() == 4 &&
    t.length() == 4 else {
    return None
  }
  let columns = [a, b, c]
  let used = [false, false, false]
  for i in 0..<3 {
    let mut pivot = -1
    for j, column in columns {
      let v = column[i].abs()
      if (v - 1.0).abs() <= 1.0e-15 {
        if pivot >= 0 || used[j] {
          return None
        }
        pivot = j
      } else if !(v <= 1.0e-15) {
        return None
      }
    }
    if pivot < 0 {
      return None
    }
    used[pivot] = true
  }
  let box = exact_box(brep)
  let from = [box.lo.x, box.lo.y, box.lo.z]
  let to = [box.hi.x, box.hi.y, box.hi.z]
  let lo = [t[0], t[1], t[2]]
  let hi = [t[0], t[1], t[2]]
  for i in 0..<3 {
    for j, column in columns {
      let (p, q) = (column[i] * from[j], column[i] * to[j])
      lo[i] += fmin(p, q)
      hi[i] += fmax(p, q)
    }
  }
  Some({
    lo: @values.vec3(lo[0], lo[1], lo[2]),
    hi: @values.vec3(hi[0], hi[1], hi[2]),
  })
}

///|
/// A joint plate's length: from 0.01 mm when `positive`, and never past 1e6 mm (`length`).
fn Run::joint_length(
  self : Run,
  fields : Map[String, Json],
  name : String,
  positive : Bool,
  refusal : String,
) -> Double raise Failure {
  let v = self.value_of(fields, name, Length)
  if !@values.is_finite(v) || v.abs() > 1.0e6 || (positive && v < 0.01) {
    raise Invalid(refusal)
  }
  v
}

///|
/// How a joint plate is laid out, but for its reaches.
fn Run::joint_settings(
  self : Run,
  f : Feature,
  refusal : String,
) -> @frame.JointSettings raise Failure {
  let bad = (name : String) => bad_frame("a joint plate's `\{name}`")
  let length = (name : String, positive : Bool) => {
    self.joint_length(f.fields, name, positive, refusal)
  }
  let two = match text_in(f.fields, "lines") {
    Some("none") => None
    Some("one") => Some(false)
    Some("two") => Some(true)
    _ => raise bad("lines")
  }
  let staggered = match text_in(f.fields, "pattern") {
    Some("opposite") => false
    Some("staggered") => true
    _ => raise bad("pattern")
  }
  let holes : @frame.JointHoles? = match two {
    None => None
    Some(two) => {
      let lines : @frame.HoleLines = if two {
        Two(gauge=length("gauge", true), staggered~)
      } else {
        One
      }
      let d0 = length("hole_diameter", true)
      let edge = length("edge_distance", true)
      let pitch = length("pitch", true)
      let end_clear = length("end_clearance", false)
      Some({ d0, edge, pitch, end_clear, lines, })
    }
  }
  let fit_holes = match field(f.fields, "fit_holes") {
    None => None
    json =>
      match whole(json) {
        Some(n) if n >= 1UL && n <= @frame.MAX_HOLES_PER_RUN.to_uint64() =>
          Some(n.to_int())
        Some(_) =>
          raise Invalid(
            "a joint plate fits 1 to \{@frame.MAX_HOLES_PER_RUN} holes a member",
          )
        None => raise bad("fit_holes")
      }
  }
  let arc = match text_in(f.fields, "edges") {
    Some("straight") => false
    Some("arc") => true
    _ => raise bad("edges")
  }
  let setback = length("setback", false)
  let cutback = length("cutback", false)
  let thickness = length("thickness", true)
  let both = match text_in(f.fields, "sides") {
    Some("one") => false
    Some("both") => true
    _ => raise bad("sides")
  }
  { arc, setback, cutback, thickness, both, holes, fit_holes, }
}

///|
/// The layout of every joint, in order (`laid_out`).
fn Run::joints_laid_out(
  self : Run,
  f : Feature,
) -> Array[(@frame.JointLayout, JointDoubts)] raise Failure {
  let joints = list_in(f.fields, "joints")
  if joints.is_empty() || joints.length() > MAX_JOINTS {
    raise Invalid("a joint plate takes 1 to \{MAX_JOINTS} joints")
  }
  let refusal = "joint plate sizes must be 0.01…1e6 mm; set-backs and clearances must be finite and within 1e6 mm"
  let settings = self.joint_settings(f, refusal)
  let reach = self.joint_length(f.fields, "reach", true, refusal)
  let lines : Map[UInt64, Array[@frame.Member]] = Map([])
  let out = []
  for joint in joints {
    guard joint is Object(joint) else {
      raise bad_frame("a joint plate's `joints`")
    }
    let listed = list_in(joint, "members")
    if listed.length() < 2 || listed.length() > @frame.MAX_JOINT_MEMBERS {
      raise Invalid("a joint takes 2 to \{@frame.MAX_JOINT_MEMBERS} members")
    }
    let members = listed.map(m => {
      guard m is Object(m) &&
        m.get("member") is Some(Object(of_)) &&
        whole(of_.get("feature")) is Some(id) &&
        text_in(of_, "line") is Some(line) else {
        raise bad_frame("a joint plate's `members`")
      }
      (m, id, line)
    })
    let named = members.map(m => m.2).join(", ")
    let laid = self.joint_laid_out(
      f, joint, members, settings, reach, refusal, lines,
    ) catch {
      // Every other refusal names its joint too.
      NotCovered(what) => raise Failure::NotCovered(what)
      Kernel(what) => raise Failure::Kernel(what)
      e => raise Failure::Invalid("joint of \{named}: \{e.message()}")
    }
    match laid {
      Ok(layout) => out.push(layout)
      Err("") => raise Invalid("joint of \{named} doesn't meet at one point")
      Err(why) =>
        raise Invalid("joint of \{named} doesn't meet at one point: \{why}")
    }
  }
  out
}

///|
/// One packer's regions: its pieces united, less the plate's holes, in the original's order.
fn packer_regions(
  pieces : Array[@values.Region2],
  circles : Array[@values.Region2],
) -> Array[@values.Region2] raise Failure {
  if circles.is_empty() && pieces.length() < 2 {
    return pieces
  }
  let left = try {
    let mut left = []
    for p in pieces {
      left = @sheetmetal.flat_combine(left, [p], union=true)
    }
    @sheetmetal.flat_combine(left, circles, union=false)
  } catch {
    e => raise NotCovered("uniting a packer's pieces (\{e})")
  }
  @frame.canonical_regions(left, FLAT_TOLERANCE)
}

///|
/// A Joint Plate feature (`evaluate`): its plates and packers, each a body of its own.
fn Run::frame_joint_plate_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a joint plate", [
    "joints", "reach", "fit_holes", "edges", "thickness", "sides", "cutback", "setback",
    "lines", "pattern", "hole_diameter", "edge_distance", "pitch", "gauge", "end_clearance",
  ])
  // (slot, whether a plate, the solid, what to say of it), in slot order within each joint
  let made : Array[(Int32, Bool, Operand, String)] = []
  for j, joint in self.joints_laid_out(f) {
    let (layout, doubts) = joint
    let plate_note = if doubts.plates { PLATE_HANGS_ON_ROUNDING } else { "" }
    let base = j * JOINT_SLOTS
    for p, slab in layout.plates {
      made.push(
        (
          base + p,
          true,
          numbered_prism(f, slab.plane, slab.region, slab.from, slab.to),
          plate_note,
        ),
      )
    }
    for far, packers in [layout.packers, layout.far_packers] {
      for packer in packers {
        for piece, region in packer_regions(packer.pieces, layout.circles) {
          if piece >= PACKER_PIECES {
            raise Invalid(
              "not supported yet: a packer in more than \{PACKER_PIECES} pieces",
            )
          }
          let slot = 2 +
            (far * @frame.MAX_JOINT_MEMBERS + packer.on) * PACKER_PIECES +
            piece
          made.push(
            (
              base + slot,
              false,
              numbered_prism(f, layout.frame, region, packer.from, packer.to),
              if doubts.packers.contains((far, packer.on)) {
                PACKER_HANGS_ON_ROUNDING
              } else {
                plate_note
              },
            ),
          )
        }
      }
    }
  }
  for one in made {
    let (slot, plate, solid, note) = one
    let name = if f.body_names.get(slot) is Some(n) && !n.is_empty() {
      self.new_name(f, slot)
    } else if plate {
      self.free_body_name(i => {
        if i == 1 {
          "Joint plate"
        } else {
          "Joint plate (\{i})"
        }
      })
    } else {
      self.free_body_name(i => "Joint plate packer \{i}")
    }
    self.apply_operands(f, [solid], "new_body", [], _ => name) |> ignore
    if !note.is_empty() && self.find(name) is Some(i) {
      self.leave(i, note)
    }
  }
}
