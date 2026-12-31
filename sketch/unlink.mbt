// Taking one curve out of a chain of equal or parallel curves. Ported from
// `unlink_curve_group` in `crates/engine/src/cmd/sketch.rs`.

///|
/// What holds the curves of a chain together.
#derive(Eq)
pub(all) enum LinkedBy {
  Equal
  Parallel
}

///|
/// The two curves that `kind` says are equal or parallel, as `by` asks.
fn LinkedBy::pair(by : LinkedBy, kind : ConstraintKind) -> (Int32, Int32)? {
  match (by, kind) {
    (Equal, Equal(a~, b~)) | (Parallel, Parallel(a~, b~)) => Some((a, b))
    _ => None
  }
}

///|
/// Take curve `curve` out of the curves that it is equal (or parallel) to: its own constraints of
/// that kind go, and where the others hung together only through it they are joined again. The
/// constraints that went and those that came. Follow it with a solve.
pub fn Sketch::unlink_curve(
  self : Sketch,
  curve : String,
  by : LinkedBy,
) -> (Array[String], Array[String]) raise SketchError {
  guard self.curve_index(curve) is Some(ci) else {
    raise Invalid("unknown curve `\{curve}`")
  }
  if self.group_refusal(curve) is Some(why) {
    raise Invalid(why)
  }
  let n = self.curves.length()
  let beside : Array[Array[Int32]] = Array::makei(n, _ => [])
  let removed = []
  for c in self.constraints {
    if !c.driven &&
      by.pair(c.kind) is Some((a, b)) &&
      a >= 0 &&
      b >= 0 &&
      a < n &&
      b < n {
      beside[a].push(b)
      beside[b].push(a)
      if a == ci || b == ci {
        removed.push(c.id)
      }
    }
  }
  if removed.is_empty() {
    raise Invalid("curve `\{curve}` has no matching group constraints")
  }
  // The curves reached from `from`, nearest first.
  let reach = (from : Int32, seen : Array[Bool]) => {
    seen[from] = true
    let found = [from]
    let mut i = 0
    while i < found.length() {
      for next in beside[found[i]] {
        if !seen[next] {
          seen[next] = true
          found.push(next)
        }
      }
      i += 1
    }
    found
  }
  let seen = Array::make(n, false)
  seen[ci] = true
  let heads = []
  for u in reach(ci, Array::make(n, false)) {
    if !seen[u] {
      heads.push(u)
      reach(u, seen) |> ignore
    }
  }
  self.constraints.retain(c => !removed.contains(c.id))
  let added = []
  for i in 1..<heads.length() {
    added.push(
      self.add_constraint(
        match by {
          Equal => Equal(a=heads[0], b=heads[i])
          Parallel => Parallel(a=heads[0], b=heads[i])
        },
      ),
    )
  }
  (removed, added)
}
