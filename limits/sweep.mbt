// Moving one value of a joint until parts meet. Ported from `sweep` of
// `crates/engine/src/cmd/motion_sweep.rs`.

///|
/// A place on the way that is clear.
#derive(Eq, Debug)
pub(all) struct Sample {
  /// In degrees or mm.
  value : Double
  /// The nearest two parts, when gaps are asked for.
  gap : (Double, String, String)?
}

///|
/// The nearest a part came to another.
#derive(Eq, Debug)
pub(all) struct Nearest {
  mm : Double
  /// The joint's value there.
  at : Double
  to : String
}

///|
/// How far a joint's value got from `from` toward `to`; values in degrees or mm.
pub(all) struct Sweep {
  index : Int32
  angle : Bool
  from : Double
  to : Double
  /// The last value clear and what stopped it there; `None` when it got to `to`.
  stop : (Double, Stop)?
  samples : Array[Sample]
  /// Of each part, in the order of their names, when gaps are asked for.
  nearest : Array[(String, Nearest)]
  /// The most a part moves between the last clear place and the parts meeting, in mm.
  refine : Double
  /// How far the meshes may be off the faces: 0 when they are all flat.
  tolerance : Double
  pairs : Int32
  /// The parts that touch at `from`. They stop it only once they go into each other.
  touching : Array[(String, String)]
  /// Those of them that only turned about their own axis.
  turning : Array[(String, String)]
  /// The pairs of bodies declared to meet, with why. They are not checked.
  intended : Array[(String, String, String)]
  /// What ran out: `samples`, `work`, `bisections` or `intersections`.
  ran_out : String?
  /// The design where it stopped, as changes to the one swept; `None` when nothing moved.
  end : @joints.Written?
}

///|
/// Moves the value `ask` names (the first when `None`) from `from` toward `to`, both entries such
/// as `90 deg` or a number, until parts meet, a loop can't close or a limit is reached
/// (`joint.sweep`). The design is only read.
pub fn Scene::sweep(
  self : Scene,
  ask : Ask,
  from : String,
  to : String,
  gaps~ : Bool = false,
) -> Sweep raise @joints.JointError {
  let id = ask.joint
  let joint = self.moving(id)
  let count = joint.kind.dofs().length()
  let index = ask.index.unwrap_or(0)
  if index < 0 || index >= count {
    raise Invalid("`index` must be below \{count}, the joint's value count")
  }
  if followed(self.assembly, id, index) is Some(why) {
    raise Invalid(why)
  }
  let angle = joint.kind.is_angle(index)
  let shown = (v : Double) => if angle { degrees(v) } else { v }
  let from = self.setting.entry(from, angle)
  let to = self.setting.entry(to, angle)
  let refine = above_zero(ask.refine, "refine", 1000.0).unwrap_or(0.01)
  let step = above_zero(ask.step, "step", 1.0e9).map(x => {
    if angle {
      radians(x)
    } else {
      x
    }
  })
  let geometry = self.checked(ask)
  if geometry.pairs.is_empty() {
    raise Invalid(
      "no pairs of parts to check: list two or more `occurrences` with bodies, or give `against`",
    )
  }
  let (geometry, intended) = geometry.set_aside()
  let swept = geometry.sweep({
    id,
    index,
    from,
    to,
    step,
    refine,
    free: false,
    gaps,
    most: MOST_SWEEP_WORK,
  })
  let nearest = swept.nearest.to_array()
  nearest.sort_by((a, b) => a.0.lexical_compare(b.0))
  let keys : Set[(Key, Key)] = Set([])
  for pair in geometry.pairs {
    keys.insert(pair.key())
  }
  let mut tolerance = 0.0
  for i in 0..<geometry.bodies.length() {
    tolerance = fmax(tolerance, geometry.solid(i).chord)
  }
  {
    index,
    angle,
    from: shown(from),
    to: shown(to),
    stop: swept.stop.map(s => (shown(s.0), s.1)),
    samples: swept.samples,
    nearest,
    refine,
    tolerance,
    pairs: keys.length(),
    touching: swept.touching,
    turning: swept.turning,
    intended,
    ran_out: swept.ran_out,
    end: self.changes(swept.end, id, index),
  }
}

///|
/// The most work of a sweep.
const MOST_SWEEP_WORK : Double = 500000000.0

///|
/// What leaving the design at `end` changes: the places, and the joints with their values. The
/// value swept is no longer given by an expression.
fn Scene::changes(
  self : Scene,
  end : Pose,
  id : UInt64,
  index : Int32,
) -> @joints.Written? {
  let transforms = []
  for i, part in end.setting.parts {
    if part.transform.columns() != self.setting.parts[i].transform.columns() {
      transforms.push((part.id, part.transform))
    }
  }
  let same = self.assembly.joints
    .iter()
    .zip(end.assembly.joints.iter())
    .all(j => j.0.values == j.1.values)
  let poses = if end.setting.poses == self.setting.poses {
    None
  } else {
    Some(end.setting.poses)
  }
  if transforms.is_empty() && poses is None && same {
    return None
  }
  let joints = end.assembly.joints.map(j => {
    if j.id == id {
      { ..j, exprs: j.exprs.with_value(index, None), }
    } else {
      j
    }
  })
  Some({
    transforms,
    poses,
    assembly: { ..end.assembly, joints, rest: self.assembly.posed(poses).rest, },
  })
}
