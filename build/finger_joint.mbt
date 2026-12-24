// Finger Joint. Ported from `eval_finger_joint` and `eval_finger_joint_pair` in
// `crates/doc/src/eval.rs` and `finger_joint.rs`, `finger_joint_body.rs` and
// `ops/finger_joint.rs` of `crates/feature-fabrication/src`.

///|
const MAX_FINGER_JOINT_BODIES : Int32 = 32

///|
/// The least width of a finger, and how far a cutter stands past its plate.
const MINIMUM_SEGMENT : Double = 1.0e-6

///|
/// What a finger joint's plates share.
priv struct FingerJoint {
  count : Int32
  clearance : Double
  edge_offset : Double
  inverted : Bool
}

///|
/// One interval along the joint, with whether the first plate keeps its material there.
priv struct Finger {
  start : Double
  end : Double
  first_keeps : Bool
}

///|
fn joint_failed(why : String) -> Failure {
  Invalid("the operation failed: finger joint: \{why}")
}

///|
/// Refuses a body the joint cannot cut as one plate (`one_plate`).
fn one_plate(body : Body, which : String) -> @brep.Brep raise Failure {
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("`\{body.name}`, which this step works on,")
  }
  if body.is_surface() {
    raise joint_failed("the \{which} body is not one closed solid")
  }
  let pieces = pieces_of(brep).length()
  if pieces > 1 {
    raise joint_failed(
      "the \{which} body is made of \{pieces} separate pieces (split it into bodies and join the plate itself)",
    )
  }
  if closed_voids(brep) > 0 {
    raise joint_failed(
      "the \{which} body has an enclosed cavity (open the cavity to a face, or fill it)",
    )
  }
  brep
}

///|
fn pieces_of(brep : @brep.Brep) -> Array[@brep.Brep] raise Failure {
  let lumps = @boolean.lumps(brep) catch {
    e => raise NotCovered("the pieces of a body (\{e.message()})")
  }
  lumps.map(l => l.brep)
}

///|
/// The outward normals of a body's flat faces and their areas (`planar_face_areas`).
fn flat_areas(brep : @brep.Brep) -> Array[(@values.Vec3, Double)] raise Failure {
  let backward : Set[Int32] = Set([])
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for used in faces {
        if !used.forward {
          backward.insert(used.face)
        }
      }
    }
  }
  let out = []
  for i, face in brep.faces {
    guard flat_side(face.surface) is Some((_, normal)) else { continue }
    let area = @tess.face_area(brep, i) catch {
      e => raise NotCovered("the area of a plate's face (\{e.message()})")
    }
    out.push((if backward.contains(i) { -normal } else { normal }, area))
  }
  out
}

///|
/// The way a plate looks: the normal of the largest pair of parallel faces, `None` where another
/// pair is as large (`plate_axis`).
fn plate_axis(faces : Array[(@values.Vec3, Double)]) -> @values.Vec3? {
  let near = 1.0e-6
  let score = (normal : @values.Vec3) => {
    let mut same = 0.0
    let mut opposite = 0.0
    for f in faces {
      let cosine = normal.dot(f.0)
      if cosine > 1.0 - near {
        same += f.1
      } else if cosine < -1.0 + near {
        opposite += f.1
      }
    }
    fmin(same, opposite)
  }
  let mut best : (@values.Vec3, Double)? = None
  for f in faces {
    let s = score(f.0)
    if !(best is Some((_, most)) && s < most) {
      best = Some((f.0, s))
    }
  }
  guard best is Some((axis, most)) && most > 0.0 else { return None }
  if faces.any(f => {
      f.0.dot(axis).abs() < 1.0 - near && score(f.0) >= most * (1.0 - near)
    }) {
    return None
  }
  Some(axis)
}

///|
/// The frame of a plate's cutters at `origin`: x along the joint, y along the plate's normal.
fn joint_frame(
  line : @values.Vec3,
  normal : @values.Vec3,
  origin : @values.Vec3,
) -> Placement raise Failure {
  let refused = joint_failed(
    "finger-joint recipe: finger_joint: an argument out of range",
  )
  guard line.normalized() is Some(x) &&
    (normal - x.scale(normal.dot(x))).normalized() is Some(y) &&
    x.cross(y).normalized() is Some(z) else {
    raise refused
  }
  {
    columns: [
      [x.x, x.y, x.z, 0.0],
      [y.x, y.y, y.z, 0.0],
      [z.x, z.y, z.z, 0.0],
      [origin.x, origin.y, origin.z, 1.0],
    ],
  }
}

///|
/// `brep` moved by the inverse of `frame`.
fn into_frame(brep : @brep.Brep, frame : Placement) -> @brep.Brep raise Failure {
  guard frame.inverse() is Some(back) else {
    raise joint_failed("an invalid placement")
  }
  moved_brep(brep, back)
}

///|
/// The fingers over `lo..hi` with their end offsets (`pattern`, `allowances`).
fn FingerJoint::fingers(
  self : FingerJoint,
  lo : Double,
  hi : Double,
  which : String,
) -> Array[Finger] raise Failure {
  let refused = (why : String) => {
    joint_failed(
      "measuring the \{which} plate's finger pattern: finger_joint: \{why}",
    )
  }
  let segments = self.count * 2 + 1
  let n = segments.to_double()
  let width = (hi - lo) / n
  if !@values.is_finite(width) || width <= MINIMUM_SEGMENT {
    raise refused("the overlap is too short for the requested finger count")
  }
  let offset = self.edge_offset
  let width = (hi - lo - offset * 2.0) / n
  if !@values.is_finite(width) || width <= MINIMUM_SEGMENT {
    raise refused(
      "edge offset leaves too little overlap for the requested finger count",
    )
  }
  if self.clearance >= width {
    raise refused("clearance must be less than a finger width")
  }
  Array::makei(segments, i => {
    let k = i.to_double()
    {
      start: lo + width * k + (if i > 0 { offset } else { 0.0 }),
      end: lo +
      width * (k + 1.0) +
      offset +
      (if i + 1 == segments { offset } else { 0.0 }),
      first_keeps: i % 2 == 0,
    }
  })
}

///|
/// One plate's cutters over one region of the overlap (`cutters_in_frame`).
fn FingerJoint::cutters(
  self : FingerJoint,
  region : @brep.Brep,
  plate : @brep.Brep,
  frame : Placement,
  retain_first : Bool,
  clip : Bool,
  which : String,
) -> Array[@brep.Brep] raise Failure {
  let region = into_frame(region, frame)
  let over = exact_box(region)
  let plate = exact_box(into_frame(plate, frame))
  let fingers = self.fingers(over.lo.x, over.hi.x, which)
  // A cutter without clearance must not reach across a notch in the overlap.
  let clip = clip &&
    boolean_brep(box_tool(over.lo, over.hi).brep, region, Cut) is Some(_)
  let half = self.clearance * 0.5
  let out = []
  for finger in fingers {
    if finger.first_keeps == retain_first {
      continue
    }
    let lo = @values.vec3(
      finger.start - half,
      plate.lo.y - MINIMUM_SEGMENT,
      over.lo.z - half,
    )
    let hi = @values.vec3(
      finger.end + half,
      plate.hi.y + MINIMUM_SEGMENT,
      over.hi.z + half,
    )
    let size = hi - lo
    if !(size.is_finite() && size.x > 0.0 && size.y > 0.0 && size.z > 0.0) {
      raise joint_failed(
        "building cutters for the \{which} plate: finger_joint: the cutter dimensions are not positive and finite",
      )
    }
    let tool = box_tool(lo, hi).brep
    let tool = if clip {
      guard boolean_brep(tool, region, Intersect) is Some((clipped, _)) else {
        continue
      }
      clipped
    } else {
      tool
    }
    out.push(moved_brep(tool, frame))
  }
  out
}

///|
/// The cutters of two plates in one frame; `None` where they do not cross or are parallel
/// (`pair_tools`).
fn FingerJoint::tools(
  self : FingerJoint,
  first : @brep.Brep,
  second : @brep.Brep,
) -> (@brep.Brep?, @brep.Brep?)? raise Failure {
  let axis = (brep : @brep.Brep, which : String) => {
    match plate_axis(flat_areas(brep)) {
      Some(axis) => axis
      None =>
        raise joint_failed(
          "finger-joint recipe: plate axis inference: the \{which} plate has no unique dominant axis",
        )
    }
  }
  let a = axis(first, "first")
  let b = axis(second, "second")
  let clip = self.clearance == 0.0 && a.dot(b).abs() <= 1.0e-6
  let cross = a.cross(b)
  guard cross.len() > 1.0e-4 && cross.normalized() is Some(line) else {
    return None
  }
  guard boolean_brep(first, second, Intersect) is Some((overlap, _)) else {
    return None
  }
  let firsts = []
  let seconds = []
  for region in pieces_of(overlap) {
    let box = exact_box(region)
    let origin = box.lo + (box.hi - box.lo).scale(0.5)
    let frame = joint_frame(line, a, origin)
    firsts.append(
      self.cutters(region, first, frame, !self.inverted, clip, "first"),
    )
    let frame = joint_frame(line, b, origin)
    seconds.append(
      self.cutters(region, second, frame, self.inverted, clip, "second"),
    )
  }
  let joined = (tools : Array[@brep.Brep]) => {
    match tools {
      [] => None
      [one] => Some(one)
      many => {
        let whole = @boolean.compound(many) catch {
          e =>
            raise Failure::NotCovered(
              "the cutters of a finger joint (\{e.message()})",
            )
        }
        Some(whole.brep)
      }
    }
  }
  Some((joined(firsts), joined(seconds)))
}

///|
/// Joins two bodies; what stops it short of an error (`eval_finger_joint_pair`).
fn Run::finger_pair(
  self : Run,
  f : Feature,
  joint : FingerJoint,
  first : String,
  second : String,
) -> String? raise Failure {
  let at = (name : String) => {
    match self.find(name) {
      Some(i) => self.bodies[i]
      None => raise Failure::Unknown("body `\{name}`")
    }
  }
  let (a, b) = (at(first), at(second))
  let one = one_plate(a, "first")
  let two = one_plate(b, "second")
  let key = "finger_joint|\{f.id}|\{a.shape.revision}|\{b.shape.revision}|\{joint.count}|\{bits(joint.clearance)}|\{bits(joint.edge_offset)}|\{joint.inverted}"
  guard joint.tools(one, two) is Some(tools) else {
    return Some(
      "finger joint left both bodies unchanged: the bodies are not unambiguous crossing plates with a usable overlap",
    )
  }
  if tools.0 is None && tools.1 is None {
    return Some(
      "finger joint left both bodies unchanged: the pattern has no material to cut",
    )
  }
  for pair in [(first, tools.0), (second, tools.1)] {
    let (name, tool) = pair
    if tool is Some(brep) {
      self.apply(
        f,
        "\{key}|\{name}",
        [{ brep, roles: brep.faces.map(_ => []), prism: None, }],
        "cut",
        [name],
      )
    }
  }
  guard at(first).shape.brep is Some(one) && at(second).shape.brep is Some(two) else {
    raise NotCovered("a finger joint's plates")
  }
  if boolean_brep(one, two, Intersect) is Some(_) {
    raise Invalid("the finger joint leaves an intersection between its bodies")
  }
  None
}

///|
fn Run::finger_joint_step(self : Run, f : Feature) -> Unit raise Failure {
  let names = f.names("bodies")
  if names.length() < 2 || names.length() > MAX_FINGER_JOINT_BODIES {
    raise Invalid(
      "a finger joint needs 2 to \{MAX_FINGER_JOINT_BODIES} different bodies",
    )
  }
  for k, name in names {
    if names[:k].contains(name) {
      raise Invalid("body `\{name}` appears more than once in the finger joint")
    }
    guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
    if self.bodies[i].component != f.component {
      raise Invalid(
        "finger-joint bodies must be in the feature's active component",
      )
    }
  }
  let count = match whole(f.fields.get("count")) {
    Some(n) if n >= 1 && n <= 64 => n.to_int()
    _ => raise Invalid("finger count must be between 1 and 64")
  }
  let clearance = self.length_of(f, "clearance")
  let edge_offset = match set_in(f.fields, "edge_offset") {
    Some(_) => self.length_of(f, "edge_offset")
    None => 0.0
  }
  if !@values.is_finite(clearance) || clearance < 0.0 {
    raise Invalid("clearance must be a non-negative length")
  }
  if !@values.is_finite(edge_offset) || edge_offset < 0.0 {
    raise Invalid("edge offset must be a non-negative length")
  }
  let joint : FingerJoint = {
    count,
    clearance,
    edge_offset,
    inverted: is_on(f.fields, "inverted"),
  }
  if names is [first, second] {
    if self.finger_pair(f, joint, first, second) is Some(why) {
      self.notes.push(why)
    }
    return
  }
  // The first body with each of the others it meets; a pair that cannot be joined is left out.
  let anchor = names[0]
  let mut applied = 0
  let start = self.notes.length()
  for second in names[1:] {
    let brep = (name : String) => {
      match self.find(name) {
        Some(i) if self.bodies[i].shape.brep is Some(brep) => brep
        _ => raise Failure::NotCovered("`\{name}`, which this step works on,")
      }
    }
    if boolean_brep(brep(anchor), brep(second), Intersect) is None {
      continue
    }
    let bodies = self.bodies.copy()
    let notes = self.notes.length()
    let stopped = try self.finger_pair(f, joint, anchor, second) catch {
      NotCovered(why) => raise Failure::NotCovered(why)
      e => Some(e.message())
    } noraise {
      why => why
    }
    match stopped {
      None => applied += 1
      Some(why) => {
        self.bodies = bodies
        self.notes.truncate(notes)
        self.notes.push(
          "finger joint `\{anchor}` / `\{second}` was not applied: \{why}",
        )
      }
    }
  }
  if applied == 0 && self.notes.length() == start {
    self.notes.push("finger joint found no intersecting body pairs")
  }
}
