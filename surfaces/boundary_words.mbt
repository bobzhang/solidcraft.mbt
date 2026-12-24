// What a boundary surface refuses, in its words. Ported from `describe`, `describe_source`,
// `below_in_tenths` and `at_most_in_tenths` of crates/kernel-solidcore/src/boundary_network.rs,
// and `point_text` of crates/kernel-solidcore/src/text.rs. New in this port: numbers written with
// a fixed count of places, as Rust's `{:.3}` and `{:.2e}` write them.

///|
/// What comes before the words of an operation that failed, where the others are invalid input.
const BNET_FAILED : String = "the operation failed: "

///|
fn bnet_failed(why : String) -> SurfacesError {
  Refused("\{BNET_FAILED}boundary surface: \{why}")
}

///|
/// `x` to `places` places.
fn bnet_fixed(x : Double, places : Int32) -> String {
  if !x.is_finite() || x.abs() >= 1.0e12 {
    return x.to_string()
  }
  let mut k = 1L
  for _ in 0..<places {
    k = k * 10L
  }
  let n = (x.abs() * k.to_double()).round().to_int64()
  let sign = if x < 0.0 { "-" } else { "" }
  if places == 0 {
    return "\{sign}\{n}"
  }
  "\{sign}\{n / k}.\{(n % k).to_string().pad_start(places, '0')}"
}

///|
/// `x` as `1.23e-4`.
fn bnet_scientific(x : Double) -> String {
  if !(x.is_finite() && x != 0.0) {
    return if x == 0.0 { "0.00e0" } else { x.to_string() }
  }
  let mut m = x.abs()
  let mut e = 0
  while m >= 10.0 && e < 400 {
    m = m / 10.0
    e += 1
  }
  while m < 1.0 && e > -400 {
    m = m * 10.0
    e -= 1
  }
  let mut n = (m * 100.0).round().to_int()
  if n >= 1000 {
    n = 100
    e += 1
  }
  let sign = if x < 0.0 { "-" } else { "" }
  "\{sign}\{n / 100}.\{(n % 100).to_string().pad_start(2, '0')}e\{e}"
}

///|
/// To a thousandth of a millimetre, without a negative zero.
fn bnet_thousandth(x : Double) -> Double {
  (x * 1000.0).round() / 1000.0 + 0.0
}

///|
/// A point for a message.
fn bnet_point(p : @values.Vec3) -> String {
  "(\{bnet_thousandth(p.x)}, \{bnet_thousandth(p.y)}, \{bnet_thousandth(p.z)})"
}

///|
fn bnet_places(p : @values.Vec3) -> String {
  "(\{bnet_fixed(p.x, 3)}, \{bnet_fixed(p.y, 3)}, \{bnet_fixed(p.z, 3)})"
}

///|
/// The largest number of tenths below `bound`.
fn below_in_tenths(bound : Double) -> Double {
  ((bound * 10.0).ceil() - 1.0) / 10.0
}

///|
/// The largest number of tenths at most `shown`.
fn at_most_in_tenths(shown : Double) -> Double {
  (shown * 10.0).floor() / 10.0
}

///|
fn bnet_unsupported(why : String) -> SurfacesError {
  Refused("not supported yet: \{why}")
}

///|
/// Why the curve `label` can't be made; `edges`: it is a chain of a body's edges.
fn bnet_source_refusal(
  label : String,
  why : Error,
  edges : Bool,
) -> SurfacesError {
  Refused(
    match why {
      BnetSource::Count => "\{label} has no curves, or too many"
      BnetSource::Apart => "\{label}: its curves don't meet end to end"
      BnetSource::NoLength => "\{label} has no length"
      BnetSource::NotEvaluated =>
        if edges {
          "\{label}: an edge can't be evaluated"
        } else {
          "\{label} can't be evaluated"
        }
      BnetSource::NotFinite =>
        "\{label} has a point that is not a finite number"
      BnetSource::Unreadable(why) => "\{label}: \{why}"
      BnetSource::NotFollowed(why) =>
        "\{label} can't be followed smoothly: \{why}"
      SurfacesError::Refused(why) => why
      SurfacesError::NotCovered(why) => return NotCovered(why)
      SurfacesError::Broken(why) => return Broken(why)
      _ => return Broken("a boundary surface: a curve can't be read")
    },
  )
}

///|
/// Why the network has no surface: `describe`. `label` names a curve.
fn bnet_refusal(
  r : @network.Refusal,
  label : (@network.CurveId) -> String,
) -> SurfacesError {
  let fitted = (what : @network.Fitted) => {
    match what {
      Curve(c) => label(c)
      CrossTangent(c) => "the cross-boundary tangent along \{label(c)}"
    }
  }
  match r {
    TooManyPieces(curve~) =>
      Refused(
        "\{BNET_FAILED}not supported yet: \{label(curve)} has more than 1024 joints between its pieces",
      )
    NotEvaluated(curve~) => Refused("\{label(curve)} can't be evaluated")
    PointMoves(curve~) =>
      Refused("\{label(curve)} is meant to be a point but moves")
    PointConditioned(curve~) =>
      Refused(
        "\{label(curve)} is a point: a continuity condition needs a curve",
      )
    StrengthOutOfRange(curve~, strength~) =>
      Refused(
        "\{label(curve)}: the tangent strength must be a number from \{@network.MIN_STRENGTH} to \{@network.MAX_STRENGTH}, not \{strength}",
      )
    NoLength(curve~) => Refused("\{label(curve)} has no length")
    Miss(a~, b~, gap~, at~, tol~) =>
      Refused(
        "\{label(a)} and \{label(b)} don't meet: they pass \{bnet_fixed(gap, 4)} mm apart near \{bnet_places(at)} (the crossing tolerance is \{tol} mm)",
      )
    CrossTwice(a~, b~) =>
      Refused("\{label(a)} and \{label(b)} cross more than once")
    NotFitted(what~, off~, joint~) => {
      let what = "\{fitted(what)} (off by \{bnet_scientific(off)} at the best fit)"
      bnet_unsupported(
        match joint {
          Some((p, angle)) =>
            "\{what} can't be fitted closely enough; its curves meet at \{bnet_point(p)} turning by \{bnet_fixed(angle * 180.0 / PI, 1)}°: a curve with a sharp corner, or one that turns very sharply, can't be part of a boundary surface"
          None =>
            "\{what} can't be fitted closely enough: a curve that turns very sharply can't be part of a boundary surface"
        },
      )
    }
    CrossedOutOfOrder(curve~) =>
      Refused("\{label(curve)} is crossed out of order")
    TooManyCurves =>
      Refused(
        "\{BNET_FAILED}not supported yet: more than \{@network.MAX_NETWORK_CURVES} curves in one direction",
      )
    ClosedBothWays(u~, v~) =>
      bnet_unsupported(
        "\{label(u)} and \{label(v)} are both closed: closed curves in both directions (a surface closed both ways round, as a torus is)",
      )
    ClosedAndOpen(closed~, open~) =>
      Refused(
        "\{label(closed)} is closed and \{label(open)} is open: the curves of one direction are all closed (rings round a tube) or all open",
      )
    ClosedConditioned(curve~) =>
      bnet_unsupported(
        "\{label(curve)} is closed: Tangent or Curvature continuity on a closed curve; set it to Position",
      )
    ConditionsBothWays =>
      bnet_unsupported(
        "continuity conditions on curves of both directions with fewer than two curves in one of them",
      )
    CurvatureBothWays =>
      bnet_unsupported(
        "curvature (G2) continuity on curves of both directions; use Tangent there",
      )
    CreasedCorner(u~, v~, degrees~) =>
      Refused(
        "the faces along \{label(u)} and \{label(v)} meet at \{bnet_fixed(degrees, 2)}° where the two curves cross: no surface is tangent to both faces there; set one of the two curves to Position",
      )
    CornerNotFitted(u~, v~, off~) =>
      bnet_unsupported(
        "the surface where \{label(u)} and \{label(v)} meet (off by \{bnet_scientific(off)} at the best fit) can't be fitted closely enough: their faces bend too differently there",
      )
    TooFewCurves =>
      Refused(
        "a boundary surface needs two curves in one direction, or crossing curves",
      )
    OneCurve => Refused("a boundary surface needs two curves in one direction")
    PointMisplaced =>
      Refused(
        "a point can stand for one side of the patch only, with curves running from it to the side across",
      )
    OutOfOrder(curve~) =>
      Refused(
        "\{label(curve)} crosses the other curves out of order (or two of them at one point)",
      )
    MeetAtEnd(a~, b~) =>
      Refused(
        "\{label(a)} and \{label(b)} meet at an end the other curves don't reach, so a surface through the curves in turn would fold back past them there. Curves that meet end to end are the sides of a patch: give the two that share a corner (the surface spans to the side across), or cross them with curves of the other direction",
      )
    PointInside(curve~) =>
      Refused(
        "\{label(curve)} lies inside the network: a point can only stand for a side",
      )
    ConditionInside(curve~) =>
      Refused(
        "\{label(curve)} lies inside the network: continuity applies only to a boundary curve",
      )
    MustStartOn(v~, u~) =>
      Refused(
        "\{label(v)} must start on \{label(u)}: it crosses it partway along",
      )
    NoDirection(v~, u~) =>
      Refused("\{label(v)} has no direction where it meets \{label(u)}")
    LeavesFace(v~, u~, continuity~, degrees~) =>
      Refused(
        "\{label(v)} meets the \{if continuity is G2 { "G2" } else { "G1" }} boundary \{label(u)} at \{bnet_fixed(degrees, 2)}° to its face: it must leave the face tangent to it there",
      )
    LeansOffFace(curve~, boundary~, degrees~, strength~) => {
      let (c, b) = (label(curve), label(boundary))
      let lower = if strength > 1.0 {
        ", lower the tangent strength of \{b} from \{strength} toward 1"
      } else {
        ""
      }
      Refused(
        "\{c} leaves the face of \{b} at \{bnet_fixed(degrees, 2)}° where it meets it: make \{c} tangent to the face there\{lower}, or set \{b} to Position",
      )
    }
    TurnsBack(v~, u~) =>
      Refused(
        "\{label(v)} turns back over the face of \{label(u)} where it meets it",
      )
    CurvatureOff(v~, u~, got~, want~) =>
      Refused(
        "\{label(v)} meets the G2 boundary \{label(u)} with a normal curvature of \{bnet_fixed(got, 5)} /mm where the face has \{bnet_fixed(want, 5)} /mm: it must follow the face's curvature there",
      )
    TangentTurnsBack(curve~) =>
      Refused(
        "the surface's tangent across \{label(curve)} would turn back over its face",
      )
    StrengthFolds(curve~, strength~, largest~) =>
      Refused(
        "\{label(curve)}: a tangent strength of \{strength} would fold the surface; try a lower strength, about \{below_in_tenths(largest)}",
      )
    StrengthNotProved(curve~, strength~, largest~) =>
      Refused(
        "\{label(curve)}: a tangent strength of \{strength} could not be shown to keep the surface from folding; try a lower strength, about \{at_most_in_tenths(largest)}",
      )
    FaceNotEvaluated(curve~, at~) =>
      Refused(
        "the face along \{label(curve)} can't be evaluated at \{bnet_places(at)}",
      )
    FaceNoNormal(curve~) =>
      Refused("the face along \{label(curve)} has no normal")
    AlongNormal(curve~) =>
      Refused("\{label(curve)} runs along its face's normal")
    NoOutward(curve~) =>
      Refused("the face along \{label(curve)} has no outward direction")
    CrossEndAndPartway =>
      Refused(
        "a curve crosses the others at the end of some and partway along others",
      )
    CrossOppositeEnds(curve~) =>
      Refused(
        "\{label(curve)} crosses the other curves at opposite ends (the start of one, the end of another): a single crossing curve must meet them all at the same end or all partway along; add another crossing curve",
      )
    CrossOutOfOrder => Refused("the curves cross out of order")
    SamePlace => Refused("two curves cross the others at the same place")
    OnEachOther(a~, b~) =>
      Refused("\{label(a)} and \{label(b)} lie on each other")
    FitFailed(what~, failure~) => {
      let fit = match what {
        Some(Curve(c)) => "the fit of \{label(c)}"
        Some(CrossTangent(c)) =>
          "the fit of the cross-boundary tangent along \{label(c)}"
        None => "the fit of the surface through the curves"
      }
      bnet_failed("\{fit} failed: \{failure}")
    }
  }
}
