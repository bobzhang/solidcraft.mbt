// The errors and the accuracy of `solidcore-hlr/src/hlr.rs`.

///|
/// Why hidden lines could not be drawn.
#derive(Eq, Debug)
pub(all) suberror HlrError {
  /// A kind of geometry or record hidden lines do not handle.
  Unsupported(String)
  /// A work budget of the options was exceeded.
  Budget(String)
  /// The caller cancelled.
  Cancelled
  /// Malformed input: a view, a placement, a body.
  Invalid(String)
}

///|
/// The error in words.
pub fn HlrError::message(self : HlrError) -> String {
  match self {
    Unsupported(what) => "not supported yet: \{what}"
    Budget(what) => "hidden lines: \{what} budget exceeded"
    Cancelled => "hidden lines: cancelled"
    Invalid(what) => "hidden lines: invalid \{what}"
  }
}

///|
pub impl Show for HlrError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// How close a drawn curve lies to the true one.
#derive(Eq, Debug)
pub(all) enum CurveAccuracy {
  /// An analytic representation without fitting.
  Analytic
  /// A producer-established bound on the deviation (mm).
  Bounded(Double)
  /// A deviation measured at samples only (mm), with no bound between them.
  Sampled(Double)
}

///|
/// The same accuracy for the curve scaled by `factor` (above 0): a deviation scales with it, and
/// an analytic curve stays analytic.
pub fn CurveAccuracy::scaled(
  self : CurveAccuracy,
  factor : Double,
) -> CurveAccuracy {
  match self {
    Analytic => Analytic
    Bounded(d) => Bounded(d * factor)
    Sampled(d) => Sampled(d * factor)
  }
}
