///|
/// The threads a series lists, from the smallest: ISO metric coarse and fine, UNC, UNF and UNEF.
/// None for the series of constant pitch, which have no list here.
pub fn Series::sizes(self : Series) -> Array[Thread]? {
  if self.is_metric() {
    Some(metric_sizes(self))
  } else {
    unified_sizes(self)
  }
}
