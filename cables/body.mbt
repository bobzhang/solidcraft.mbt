// What the body of a saved route's cable follows where its anchors are. Ported from
// `crates/doc/src/eval_cable_body.rs`. The shape is found afresh from the anchors, and from the
// shape that was accepted if there is one: how the parts came there makes no difference.

///|
/// An anchor in the world: its point, and which way the cable runs and a flat cable's face looks
/// there, of any length.
pub(all) struct Held {
  point : @values.Vec3
  direction : @values.Vec3?
  normal : @values.Vec3?
}

///|
/// What a cable's body is swept along.
pub(all) enum CableWay {
  Round(path~ : Array[@geom.PathSpan], diameter~ : Double)
  Flat(path~ : Array[@geom.PathSpan], lay~ : Lay, ribbon~ : Ribbon)
}

///|
/// What the body of the cable follows, and a note about corners rounded smaller than
/// `corner_radius` to fit. That radius is for the corners that a route without lengths turns at
/// and doesn't round itself: without it such a corner is refused.
pub fn CableRoute::way(
  self : CableRoute,
  held : Array[Held],
  corner_radius? : Double,
) -> (CableWay, String?) raise @design.DesignError {
  if held.length() != self.anchors.length() {
    refuse("cable route `\{self.name}` has other anchors")
  }
  let pose = held.map(h => h.point)
  if self.ribbon is Some(ribbon) {
    if !(ribbon.width > 0.0 &&
      ribbon.thickness > 0.0 &&
      @values.is_finite(ribbon.width) &&
      @values.is_finite(ribbon.thickness)) {
      refuse(
        "cable route `\{self.name}`'s flat cable needs a width and a thickness above 0",
      )
    }
    if self.lengths is Some(_) {
      refuse(
        "cable route `\{self.name}` is a flat cable of set lengths, whose shape is not solved yet: take its lengths off to lay it along its anchors",
      )
    }
    let (corners, note) = self.body_bends(pose, corner_radius)
    let laid = laid_ribbon(pose, corners, held.map(h => h.normal)) catch {
      Laid(why) => self.not_laid(why)
      NoFace =>
        refuse(
          "nothing holds the face of the flat cable of route `\{self.name}`: give an anchor its normal, or round a corner that it lies flat around",
        )
      NormalAlong(i) =>
        refuse(
          "anchor \{i + 1} of cable route `\{self.name}` has a normal along the route there: a flat cable's face looks across it",
        )
      Disagreeing(i) =>
        refuse(
          "anchor \{i + 1} of cable route `\{self.name}` is where the anchor before it is, and its normal holds the cable's face another way",
        )
    }
    return (Flat(path=laid.path, lay=laid.lay, ribbon~), note)
  }
  guard self.od is Some(diameter) &&
    diameter > 0.0 &&
    @values.is_finite(diameter) else {
    refuse(
      "cable route `\{self.name}` needs the cable's outside diameter for its body",
    )
  }
  if self.lengths is Some(lengths) {
    let seed = match self.accepted {
      Some(accepted) => accepted.seed()
      None => None
    }
    let shape = self.solved(held, lengths, seed?)
    guard shape.arcs(SWEEP_ARC_TURN) is Some(path) else {
      refuse(
        "the cable of route `\{self.name}` turns too sharply to have a body where the parts are now",
      )
    }
    return (Round(path~, diameter~), None)
  }
  let (corners, note) = self.body_bends(pose, corner_radius)
  let path = laid_arcs(pose, corners) catch { why => self.not_laid(why) }
  (Round(path~, diameter~), note)
}

///|
/// The shape of the route's cable of these lengths through its anchors.
pub fn CableRoute::solved(
  self : CableRoute,
  held : Array[Held],
  lengths : Array[Double],
  seed? : Shape,
) -> Shape raise @design.DesignError {
  if held.length() != self.anchors.length() {
    refuse("cable route `\{self.name}` has other anchors")
  }
  let anchors : Array[Anchor] = self.anchors.mapi((i, a) => {
    point: held[i].point,
    slides: a.slides,
    direction: held[i].direction,
  })
  shape(anchors, lengths, seed?) catch {
    Invalid(why) => refuse("cable route `\{self.name}`: \{why}")
    TooShort(first~, last~, by~) =>
      refuse(
        "the cable of route `\{self.name}` is \{(by * 10.0).ceil() / 10.0} mm too short to reach from anchor \{first + 1} to anchor \{last + 2} where the parts are now",
      )
    Straightened(span~, anchor~) =>
      refuse(
        "the cable of route `\{self.name}` is pulled straight from anchor \{span + 1} to anchor \{span + 2} where the parts are now, so it cannot leave anchor \{anchor + 1} along its direction",
      )
    Unsettled(..) | Wall(_) =>
      refuse(
        "the shape of the cable of route `\{self.name}` did not settle where the parts are now",
      )
  }
}

///|
/// The corners that the body rounds: the route's own, and with a radius every other one where it
/// turns, as large as fits.
fn CableRoute::body_bends(
  self : CableRoute,
  pose : Array[@values.Vec3],
  radius : Double?,
) -> (Array[(Int32, Double)], String?) raise @design.DesignError {
  let own = []
  for i, a in self.anchors {
    if a.round && a.radius is Some(r) {
      own.push((i, r))
    }
  }
  guard radius is Some(radius) else { return (own, None) }
  guard body_corners(pose, own, radius) is Some((all, smaller)) else {
    refuse(
      "the body of cable route `\{self.name}` needs a corner radius above 0 mm",
    )
  }
  if smaller.is_empty() {
    return (all, None)
  }
  let at = smaller.map(c => {
    "anchor \{c.0 + 1} at \{(c.1 * 100.0).round() / 100.0} mm"
  })
  (
    all,
    Some(
      "cable route `\{self.name}`: the corner radius of \{radius} mm does not fit every corner where the parts are now, so the body is rounded less there: \{at.join(", ")}",
    ),
  )
}

///|
/// Why the route can't be laid along its anchors.
fn[T] CableRoute::not_laid(
  self : CableRoute,
  why : LaidError,
) -> T raise @design.DesignError {
  let name = self.name
  refuse(
    match why {
      NoRoute =>
        "cable route `\{name}` needs two anchors apart, and its rounded corners between them"
      Sharp(i) =>
        "cable route `\{name}` turns at anchor \{i + 1} without rounding it, and no cable's body turns so: round that corner, give the body a corner radius, or give the route its cable's lengths"
      Rounding(Short(span~, by~)) =>
        "the rounded corners of cable route `\{name}` do not fit between anchors \{span + 1} and \{span + 2} where the parts are now, \{(by * 100.0).ceil() / 100.0} mm are missing: make their radii smaller"
      Rounding(SpanUnclear(span~, ..)) =>
        "the rounded corners of cable route `\{name}` only just meet between anchors \{span + 1} and \{span + 2} where the parts are now: make their radii smaller"
      Rounding(FoldBack(i)) =>
        "cable route `\{name}` turns straight back at anchor \{i + 1} where the parts are now, which no arc rounds"
      Rounding(Coincident(i) | NearFoldBack(i) | NearCoincident(i)) =>
        "the corner of cable route `\{name}` at anchor \{i + 1} can't be rounded where the parts are now"
      Rounding(Fits(_)) => "cable route `\{name}`'s rounded corners"
    },
  )
}

///|
/// Why a cable has no shape at a pose, in words.
pub fn ShapeError::said(self : ShapeError) -> String {
  match self {
    Invalid(why) => why
    TooShort(first~, last~, by~) =>
      "the cable is \{(by * 10.0).ceil() / 10.0} mm too short to reach from anchor \{first + 1} to anchor \{last + 2} at this pose"
    Straightened(span~, anchor~) =>
      "the cable is pulled straight from anchor \{span + 1} to anchor \{span + 2} at this pose, so it cannot leave anchor \{anchor + 1} along its direction"
    Unsettled(..) | Wall(_) => "the cable's shape did not settle at this pose"
  }
}
