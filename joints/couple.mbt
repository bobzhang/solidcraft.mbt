// Making motion links, gears, racks and screws (`motion_link`, `gear`, `rack_pinion`, `screw` of
// `crates/engine/src/cmd/joints.rs`).

///|
/// What a motion link or a coupling made.
pub(all) struct Linked {
  placed : Placed
  /// Its place among the motion links.
  link : Int32
  /// b's value per a's, in the units the joints show: degrees and mm.
  ratio : Double
}

///|
/// What two joints are coupled as. A size left out is the one of the coupling that is replaced.
pub(all) enum NewCoupling {
  Gears(ra~ : Size?, rb~ : Size?, internal~ : Bool)
  Rack(radius~ : Size?)
  /// `pitch` is the travel of a turn.
  Thread(pitch~ : Size?)
}

///|
/// What a link's ratio in degrees and mm is times to be the one stored, in radians and mm.
fn Assembly::ratio_scale(self : Assembly, a : Var, b : Var) -> Double {
  let unit = (v : Var) => {
    if self.joint(v.0) is Some(j) && j.kind.is_angle(v.1) {
      TAU / 360.0
    } else {
      1.0
    }
  }
  unit(b) / unit(a)
}

///|
/// A joint's first value that turns, or that travels.
fn Joint::value_index(self : Joint, turn : Bool) -> Int32? {
  for i in 0..<self.kind.count() {
    if self.kind.is_angle(i) == turn {
      return Some(i)
    }
  }
  None
}

///|
/// Whether `l` may be added, or be put in place of link `replace`: a value follows one other
/// at most, and none follows itself through the others.
fn Assembly::check_link(
  self : Assembly,
  l : MotionLink,
  replace : Int32?,
) -> Unit raise JointError {
  match replace {
    Some(i) =>
      if i < 0 || i >= self.links.length() {
        raise Invalid("no such motion link")
      }
    None =>
      if self.links.length() >= MAX_JOINTS {
        raise Invalid("too many motion links")
      }
  }
  let others = []
  for i, k in self.links {
    if replace != Some(i) {
      others.push(k)
    }
  }
  let name = (id : UInt64) => {
    match self.joint(id) {
      Some(j) => j.name
      None => ""
    }
  }
  if others.any(k => k.b == l.b && k.ib == l.ib) {
    raise Invalid(
      "\{name(l.b)} already follows a motion link: couple it the other way round (as a)",
    )
  }
  let visited : Vars = SortedSet([(l.a, l.ia)])
  let stack : Array[Var] = [(l.a, l.ia)]
  while stack.pop() is Some(at) {
    if at == (l.b, l.ib) {
      raise Invalid(
        "\{name(l.b)} already drives \{name(l.a)} through motion links",
      )
    }
    for k in others {
      if (k.b, k.ib) == at && !visited.contains((k.a, k.ia)) {
        visited.insert((k.a, k.ia))
        stack.push((k.a, k.ia))
      }
    }
  }
}

///|
/// With `l` added, or in place of link `replace`, and solved.
fn Setting::with_link(
  self : Setting,
  assembly : Assembly,
  l : MotionLink,
  replace : Int32?,
) -> Linked raise JointError {
  let links = assembly.links.copy()
  let link = match replace {
    Some(i) => {
      links[i] = l
      i
    }
    None => {
      links.push(l)
      links.length() - 1
    }
  }
  {
    placed: self.resolve({ ..assembly, links, }),
    link,
    ratio: l.ratio / assembly.ratio_scale((l.a, l.ia), (l.b, l.ib)),
  }
}

///|
/// Value `b.1` of joint `b.0` follows value `a.1` of joint `a.0`: `ratio` times it plus `offset`,
/// both in the units the joints show (`joint.motion_link`).
pub fn Setting::link(
  self : Setting,
  assembly : Assembly,
  a : (UInt64, Int32),
  b : (UInt64, Int32),
  ratio : Double,
  offset? : String,
  replace? : Int32,
) -> Linked raise JointError {
  let ja = assembly.find_joint(a.0)
  let jb = assembly.find_joint(b.0)
  if a.0 == b.0 {
    raise Invalid("link two different joints")
  }
  if !@values.is_finite(ratio) {
    raise Invalid("`ratio` must be a number")
  }
  if a.1 < 0 || b.1 < 0 || a.1 >= ja.kind.count() || b.1 >= jb.kind.count() {
    raise Invalid("the linked joints need moving values at those indices")
  }
  let l = MotionLink::{
    a: a.0,
    ia: a.1,
    b: b.0,
    ib: b.1,
    ratio: ratio * assembly.ratio_scale(a, b),
    offset: match offset {
      Some(e) => self.entry(e, jb.kind.is_angle(b.1))
      None => 0.0
    },
    offset_expr: typed(offset),
    coupling: None,
    lift: [],
    carried_cam: false,
  }
  assembly.check_link(l, replace)
  self.with_link(assembly, l, replace)
}

///|
/// Couples joints `a` and `b` as gears, a rack and its pinion, or a screw, b staying where it is
/// (`joint.gear`, `joint.rack_pinion`, `joint.screw`). A screw may be one joint that turns and
/// slides: then `a` is `b`.
pub fn Setting::couple(
  self : Setting,
  assembly : Assembly,
  a : UInt64,
  b : UInt64,
  coupling : NewCoupling,
  reverse~ : Bool = false,
  replace? : Int32,
) -> Linked raise JointError {
  let ja = assembly.find_joint(a)
  let jb = assembly.find_joint(b)
  let own = a == b && coupling is Thread(_)
  if a == b && !own {
    raise Invalid("couple two different joints")
  }
  let turn_and_travel = () => {
    if own {
      guard ja.value_index(true) is Some(ia) &&
        ja.value_index(false) is Some(ib) else {
        raise JointError::Invalid(
          "a screw on one joint needs a joint that turns and slides (cylindrical); or give a and b",
        )
      }
      return (ia, ib)
    }
    match
      (
        ja.value_index(true),
        jb.value_index(false),
        ja.value_index(false),
        jb.value_index(true),
      ) {
      (Some(ia), Some(ib), _, _) | (_, _, Some(ia), Some(ib)) => (ia, ib)
      _ =>
        raise JointError::Invalid(
          "couple a joint that turns (revolute) with one that slides (slider)",
        )
    }
  }
  let old = match replace {
    Some(i) if i >= 0 && i < assembly.links.length() =>
      assembly.links[i].coupling
    _ => None
  }
  let size = (given : Size?, was : Size?, key : String) => {
    match (given, was) {
      (Some(Expression(e)), _) => Size::Expression(e.trim().to_owned())
      (Some(size), _) | (None, Some(size)) => size
      (None, None) =>
        raise JointError::Invalid(
          "`\{key}` must be a length (mm or an expression) or a round face ({circle: [x, y, z]})",
        )
    }
  }
  let ((ia, ib), coupling) = match coupling {
    Gears(ra~, rb~, internal~) => {
      let turn = (j : Joint) => {
        match j.value_index(true) {
          Some(i) => i
          None =>
            raise JointError::Invalid(
              "gears need two joints that turn (revolute)",
            )
        }
      }
      let at = (turn(ja), turn(jb))
      let (wa, wb) = match old {
        Some(Gear(ra~, rb~, ..)) => (Some(ra), Some(rb))
        _ => (None, None)
      }
      (
        at,
        Coupling::Gear(
          ra=size(ra, wa, "ra"),
          rb=size(rb, wb, "rb"),
          internal~,
          reverse~,
        ),
      )
    }
    Rack(radius~) => {
      let was = if old is Some(RackPinion(radius~, ..)) {
        Some(radius)
      } else {
        None
      }
      (
        turn_and_travel(),
        RackPinion(radius=size(radius, was, "radius"), reverse~),
      )
    }
    Thread(pitch~) => {
      let was = if old is Some(Screw(pitch~, ..)) { Some(pitch) } else { None }
      (turn_and_travel(), Screw(pitch=size(pitch, was, "pitch"), reverse~))
    }
  }
  let l = MotionLink::{
    a,
    ia,
    b,
    ib,
    ratio: 1.0,
    offset: 0.0,
    offset_expr: None,
    coupling: Some(coupling),
    lift: [],
    carried_cam: false,
  }
  assembly.check_link(l, replace)
  let l = { ..l, ratio: self.coupled(assembly.joints, l).unwrap_or(1.0), }
  let vals = assembly.joint_values()
  let value = (v : Var) => value_at(vals, v).unwrap_or(0.0)
  let offset = value((b, ib)) - l.follow(value((a, ia)))
  if !@values.is_finite(offset) {
    raise Invalid("the coupling gives the driven joint no value where it is")
  }
  self.with_link(assembly, { ..l, offset, }, replace)
}
