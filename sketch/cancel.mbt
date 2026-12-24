// Stopping a solve part way. Ported from `crates/sketch/src/cancel.rs` and the
// token it uses; there is one thread here, so a token is a plain flag.

///|
/// Asked between the steps of a solve whether to stop.
struct CancelToken {
  mut cancelled : Bool
  /// Questions left before it cancels itself; negative for never.
  mut polls : Int32
}

///|
pub fn CancelToken::new() -> CancelToken {
  { cancelled: false, polls: -1, }
}

///|
/// A token that is cancelled once it has been asked `polls` times.
pub fn CancelToken::after_polls(polls : Int32) -> CancelToken {
  { cancelled: false, polls: if polls < 0 { 0 } else { polls }, }
}

///|
pub fn CancelToken::cancel(self : CancelToken) -> Unit {
  self.cancelled = true
}

///|
pub fn CancelToken::is_cancelled(self : CancelToken) -> Bool {
  if self.cancelled {
    return true
  }
  if self.polls == 0 {
    self.cancelled = true
  } else if self.polls > 0 {
    self.polls -= 1
  }
  self.cancelled
}

///|
/// The tokens in force, the innermost last.
let current : Array[CancelToken] = []

///|
/// Run `f` under `token`: a solve in it stops once the token, or one this call
/// is itself under, is cancelled.
pub fn[R] within(token : CancelToken, f : () -> R) -> R {
  current.push(token)
  let out = f()
  current.pop() |> ignore
  out
}

///|
fn cancelled() -> Bool {
  current.any(t => t.is_cancelled())
}
