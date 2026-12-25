// Ported from solidcore/crates/solidcore-hlr/src/hlr/silhouette.rs (`SilhouetteClip`).

///|
/// A strip of a plane in which straight outlines aren't drawn: between two legs of a stepped cut.
struct OutlineClip {
  origin : Vec3
  along : Vec3
  up : Vec3
  normal : Vec3
  width : Double
  heights : Array[Pair]
  tolerance : Double
}

///|
/// The strip from `start` to `end` along its base and over the sorted, disjoint `heights` along
/// `up`, which is square to the base.
pub fn OutlineClip::new(
  start : Vec3,
  end : Vec3,
  up : Vec3,
  heights : Array[(Double, Double)],
  tolerance : Double,
) -> OutlineClip? {
  let base = end - start
  guard base.normalized() is Some(along) && up.normalized() is Some(up) else {
    return None
  }
  if along.dot(up).abs() > 1.0e-9 ||
    !(tolerance >= 0.0 && tolerance < infinity) ||
    !heights.all(h => h.0.abs() < infinity && h.1.abs() < infinity && h.0 < h.1) {
    return None
  }
  for i in 1..<heights.length() {
    if !(heights[i - 1].1 <= heights[i].0) {
      return None
    }
  }
  Some({
    origin: start,
    along,
    up,
    normal: along.cross(up),
    width: base.len(),
    heights,
    tolerance,
  })
}

///|
/// The parts of a line's sorted, disjoint ranges outside the strip, 0 at `a` and 1 at `b`.
pub fn OutlineClip::remaining(
  self : OutlineClip,
  a : Vec3,
  b : Vec3,
  ranges : Array[(Double, Double)],
) -> Array[(Double, Double)] {
  if ranges.is_empty() {
    return ranges
  }
  let a = a - self.origin
  let b = b - self.origin
  let tol = self.tolerance
  if !(self.normal.dot(a).abs() <= tol && self.normal.dot(b).abs() <= tol) {
    return ranges
  }
  let flat = (p : Vec3) => vec3(0.0, self.along.dot(p), self.up.dot(p))
  let p = flat(a)
  let d = flat(b - a)
  let len = (b - a).len()
  if !(len > 0.0 && len < infinity) {
    return ranges
  }
  let cuts = self.heights.filter_map(h => {
    guard slab(p, d, vec3(0.0, -tol, h.0), vec3(0.0, self.width + tol, h.1))
      is Some((lo, hi)) &&
      lo < hi else {
      return None
    }
    Some((lo, hi))
  })
  if cuts.is_empty() {
    return ranges
  }
  // The heights come in reverse where the line runs down.
  if d.z < 0.0 {
    cuts.rev_in_place()
  }
  let eps = tol / len
  let kept = []
  for range in ranges {
    let (lo, hi) = range
    let mut cursor = lo
    let mut met = false
    for cut in cuts {
      if cut.1 <= lo || cut.0 >= hi {
        continue
      }
      met = true
      if cut.0 > cursor + eps {
        kept.push((cursor, cut.0))
      }
      cursor = cursor.fmax(cut.1)
    }
    if !met {
      kept.push(range)
    } else if hi > cursor + eps {
      kept.push((cursor, hi))
    }
  }
  kept
}

///|
/// Leaves out the parts of straight outlines that lie in these strips.
pub fn Prepared::clip_outlines(
  self : Prepared,
  clips : Array[OutlineClip],
) -> Unit {
  for clip in clips {
    self.outline_clips.push({ ..clip, origin: clip.origin - self.offset, })
  }
}

///|
test "an outline running down keeps the gaps between the covered heights" {
  guard OutlineClip::new(
      vec3(37.0, 2.0, 0.0),
      vec3(37.0, 38.0, 0.0),
      vec3(0.0, 0.0, 1.0),
      [(2.0, 4.0), (6.0, 8.0)],
      1.0e-6,
    )
    is Some(clip) else {
    fail("a strip")
  }
  // The height is 10 (1 - t), so the covered ones take t = 0.2..0.4 and 0.6..0.8.
  let kept = clip.remaining(vec3(37.0, 10.0, 10.0), vec3(37.0, 10.0, 0.0), [
    (0.0, 0.5),
    (0.55, 1.0),
  ])
  assert_true(kept == [(0.0, 0.2), (0.4, 0.5), (0.55, 0.6), (0.8, 1.0)])
}
