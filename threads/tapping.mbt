///|
/// The drills a hole tapped with this thread is made with, from the narrowest to the widest: the
/// basic minor diameter and the standard drill (`tap_drill_range` of the original's `threads`).
/// None for a Unified thread, whose drills are a table that isn't here.
pub fn Thread::drill_range(self : Thread) -> (Double, Double)? {
  guard self.series.is_metric() else { return None }
  let minor = 2.0 * self.groove(internal=true).crest_r
  let drill = self.drill()
  Some(if minor <= drill { (minor, drill) } else { (drill, minor) })
}
