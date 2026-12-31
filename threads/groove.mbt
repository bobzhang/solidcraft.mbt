// The groove between a thread's teeth (`Groove` in `catalogue.rs`): the 60 degree profile of
// ISO 68-1, its diameters exact and not by the printed factors.

///|
/// The groove of one side of a thread, millimetres.
#derive(Eq, @debug.Debug)
pub(all) struct Groove {
  internal : Bool
  pitch : Double
  /// The radius of the teeth's crest: outermost on a shaft, innermost in a hole.
  crest_r : Double
  /// How wide a tooth is there, along the axis.
  crest_flat : Double
  root_r : Double
  /// How deep the thread engages a basic mate.
  basic_depth : Double
}

///|
/// Half the angle between the flanks, radians.
const FLANK : Double = 0.5235987755982988

///|
/// The basic groove of the thread.
pub fn Thread::groove(self : Thread, internal~ : Bool) -> Groove {
  let h = self.pitch * 3.0.sqrt() / 2.0
  let major = self.major
  let at_pitch = major - 3.0 * h / 4.0
  let minor = major - 5.0 * h / 4.0
  let (crest, root) = if internal { (minor, major) } else { (major, minor) }
  {
    internal,
    pitch: self.pitch,
    crest_r: crest / 2.0,
    crest_flat: self.pitch / 2.0 -
    (crest - at_pitch).abs() / 2.0 * (2.0 * @det.tan(FLANK)),
    root_r: root / 2.0,
    basic_depth: (major - minor) / 2.0,
  }
}

///|
/// The groove at the middle of a class's limits of size, the basic one without a class.
pub fn Thread::modelled_groove(
  self : Thread,
  internal~ : Bool,
  class : String?,
) -> Groove raise Unread {
  let basic = self.groove(internal~)
  guard class is Some(class) else { return basic }
  // One that is only worked out, not listed, is for a thread that is only noted (`class_named`).
  self.check_class(class, internal~)
  if !self.offered(internal).contains(class) {
    raise Refused("`\{self.designation}` has no class \{shown(class)}")
  }
  guard self.series.is_metric() &&
    Class::from_name(class) is Some(c) &&
    c.is_internal() == internal &&
    c.limits(self.major, self.pitch) is Some(limits) else {
    raise NotCovered("a modelled thread in class \{class}")
  }
  let h = self.pitch * 3.0.sqrt() / 2.0
  let basic_pitch = self.major - 3.0 * h / 4.0
  let at_pitch = (limits.pitch.0 + limits.pitch.1) / 2.0
  let moved = at_pitch - basic_pitch
  let crest = (limits.crest.0 + limits.crest.1) / 2.0
  // The root is open on its far side: where the flanks bring it, but not past its limit.
  let root = if internal {
    fmax(2.0 * basic.root_r + moved, limits.root)
  } else {
    fmin(2.0 * basic.root_r + moved, limits.root)
  }
  let into = (from : Double, r : Double) => {
    if internal {
      r - from
    } else {
      from - r
    }
  }
  let widen = 2.0 * @det.tan(FLANK)
  let tooth = basic.crest_flat + into(basic.crest_r, basic_pitch / 2.0) * widen
  let crest_r = crest / 2.0
  let crest_flat = tooth - into(crest_r, at_pitch / 2.0) * widen
  let root_flat = self.pitch - crest_flat - into(crest_r, root / 2.0) * widen
  guard crest_flat > 0.0 && root_flat >= 0.0 && into(crest_r, root / 2.0) > 0.0 else {
    raise NotCovered("a modelled thread in class \{class}")
  }
  let minor = self.major - 5.0 * h / 4.0
  {
    ..basic,
    crest_r,
    crest_flat,
    root_r: root / 2.0,
    basic_depth: if internal {
      (self.major - crest) / 2.0
    } else {
      (crest - minor) / 2.0
    },
  }
}

///|
/// The groove with every radius moved by `by`.
pub fn Groove::moved(self : Groove, by : Double) -> Groove {
  { ..self, crest_r: self.crest_r + by, root_r: self.root_r + by, }
}

///|
/// How wide the groove is along the axis at radius `r`.
pub fn Groove::width(self : Groove, r : Double) -> Double {
  let into = if self.internal { r - self.crest_r } else { self.crest_r - r }
  self.pitch - self.crest_flat - into * (2.0 * @det.tan(FLANK))
}

///|
/// How far the original's cutting section goes past the crest into the air.
pub fn Groove::reach(self : Groove) -> Double {
  fmin(
    (if self.internal { 0.1 } else { 0.05 }) * self.pitch,
    self.crest_flat / (4.0 * @det.tan(FLANK)),
  )
}
