// Why a weld has no bead.

///|
#derive(Debug)
pub(all) suberror Refusal {
  /// It doesn't build in the original either, in its words.
  Refused(String)
  /// One of its sizes is too large; the largest that fits.
  TooLarge(key~ : String, asked~ : Double, fits~ : Double)
  /// The original may build it; this port doesn't.
  NotCovered(String)
}

///|
pub fn Refusal::message(self : Refusal) -> String {
  match self {
    Refused(why) => why
    TooLarge(key~, asked~, fits~) =>
      "size \{key} \{shown(asked)} does not fit this joint: the largest that fits is \{shown(fits)}"
    NotCovered(why) => "This port can't do that yet: \{why}"
  }
}

///|
fn[T] refuse(why : String) -> T raise Refusal {
  raise Refused(why)
}

///|
fn[T] picks_refused(why : String) -> T raise Refusal {
  raise Refused("the weld's picks do not say where it goes: \{why}")
}

///|
fn[T] uncovered(why : String) -> T raise Refusal {
  raise NotCovered(why)
}

///|
/// Runs `f`; what the modeller can't do is not covered here.
fn[T] made(f : () -> T raise) -> T raise Refusal {
  f() catch {
    Refusal::Refused(why) => raise Refused(why)
    Refusal::TooLarge(key~, asked~, fits~) =>
      raise TooLarge(key~, asked~, fits~)
    Refusal::NotCovered(why) => raise NotCovered(why)
    @boolean.BooleanError::NotCovered(why) => uncovered("a weld beside \{why}")
    @boolean.BooleanError::BadOperand(why)
    | @boolean.BooleanError::Ambiguous(why)
    | @boolean.BooleanError::Failed(why) => uncovered("a weld here (\{why})")
    @extrude.ExtrudeError::Failed(why) => uncovered("a weld here (\{why})")
    e => uncovered("a weld here (\{e})")
  }
}
