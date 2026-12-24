// Where an open offset curve is cut back at its free ends when it runs nearer to its
// source than the offset distance there. Past a fold over a bend tighter than the
// distance right at the end of an open curve, the plain offset's tail comes back over the
// source without crossing the rest of the offset, so no crossing trims it. Ported from
// `crates/cad-geom/src/offset_ends.rs`.

///|
/// The most halvings that narrow each cut down.
const CUT_BISECTIONS : Int32 = 64

///|
/// The ends an open offset on `0..=span` keeps, sampled at the rising `samples`, when
/// either free end is nearer to the source than the distance, which `nearer` tells of a
/// parameter (`None` when it cannot). Each such end moves to the kept side of the
/// boundary between the kept sample nearest that end and its neighbour toward the end.
///
/// Every sample between the two cuts must be kept as well: cutting the ends does not
/// mend an offset that comes too near somewhere between them. A sample that cannot be
/// judged counts as nearer. `None` when neither end is nearer, when an end or a halving
/// cannot be judged, when no sample is kept, or when nothing would be left.
pub fn cut_back_free_ends(
  span : Double,
  samples : ArrayView[Double],
  nearer : (Double) -> Bool?,
) -> (Double, Double)? {
  let n = samples.length()
  if n < 2 {
    return None
  }
  let kept = samples.map(u => nearer(u) == Some(false))
  // The last kept point on the way from a kept parameter to a nearer one.
  let cut = (kept : Double, gone : Double) => {
    let mut kept = kept
    let mut gone = gone
    for _ in 0..<CUT_BISECTIONS {
      let mid = (kept + gone) / 2.0
      if mid == kept || mid == gone {
        break
      }
      match nearer(mid) {
        None => return None
        Some(true) => gone = mid
        Some(false) => kept = mid
      }
    }
    Some(kept)
  }
  let mut lo = 0.0
  let mut hi = span
  guard nearer(span) is Some(end_gone) else { return None }
  if end_gone {
    let mut k = n - 1
    while k >= 0 && !kept[k] {
      k -= 1
    }
    guard k >= 0 &&
      cut(samples[k], if k + 1 < n { samples[k + 1] } else { span }) is Some(u) else {
      return None
    }
    hi = u
  }
  guard nearer(0.0) is Some(start_gone) else { return None }
  if start_gone {
    guard kept.search(true) is Some(k) &&
      k >= 1 &&
      cut(samples[k], samples[k - 1]) is Some(u) else {
      return None
    }
    lo = u
  }
  if !(hi > lo && (lo > 0.0 || hi < span)) {
    return None
  }
  for k, u in samples {
    if u > lo && u < hi && !kept[k] {
      return None
    }
  }
  Some((lo, hi))
}
