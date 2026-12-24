// `crates/sketch/src/profiles.rs`: what counts as drawn where a sketch has links and
// text (`find_drawn_profiles`, `drawn_sketch`, `text_counters`).

///|
/// Profiles of the drawn geometry only: linked reference curves (projections) are left
/// out; intersections and text outlines count as drawn.
pub fn find_drawn_profiles(sk : @sketch.Sketch) -> Array[Profile] {
  find_profiles(drawn_sketch(sk).unwrap_or(sk))
}

///|
/// The sketch with its linked reference curves (projections; not intersections or text)
/// made construction, as `find_drawn_profiles` searches it; `None` when it has none to leave
/// out.
pub fn drawn_sketch(sk : @sketch.Sketch) -> @sketch.Sketch? {
  if sk.links.all(l => l.kind is Text) {
    return None
  }
  let drawn = Set::from_iter(
    sk.links.iter().filter(l => l.kind is (Intersect | Text)).map(l => l.id),
  )
  let d = sk.copy()
  for c in d.curves {
    if c.link is Some(link) && !drawn.contains(link) {
      c.construction = true
    }
  }
  Some(d)
}

///|
/// The profiles without text counters: a profile bounded by text outlines alone that lies
/// inside an odd number of other such profiles is the counter of a letter (the hole of A, B,
/// 8...), which the letter's own profile already has as a hole. What "all profiles" means for
/// text: the letters, not the letters with their counters filled in.
pub fn without_text_counters(
  sk : @sketch.Sketch,
  profiles : Array[Profile],
) -> Array[Profile] {
  let counters = text_counters(sk, profiles)
  let out = []
  for i, p in profiles {
    if !counters[i] {
      out.push(p)
    }
  }
  out
}

///|
/// A profile bounded by text alone, with a point on its outer loop.
priv struct TextLoop {
  profile : Int32
  outline : @geom.Ring[@values.Vec2]
  bounds : @geom.Aabb2
  area : Double
  probe : @values.Vec2
}

///|
/// For each of `profiles`, whether it is the counter of a letter (see
/// `without_text_counters`). The original keeps the loops at each `x` in a list; here every
/// pair is tried, boxes first, with the same answer.
pub fn text_counters(
  sk : @sketch.Sketch,
  profiles : Array[Profile],
) -> Array[Bool] {
  let counters = Array::make(profiles.length(), false)
  let links = Set::from_iter(
    sk.links.iter().filter(l => l.kind is Text).map(l => l.id),
  )
  if links.is_empty() {
    return counters
  }
  let text = Set([])
  for c in sk.curves {
    if c.link is Some(link) && links.contains(link) {
      text.insert(c.id)
    }
  }
  let loops : Array[TextLoop] = []
  for i, p in profiles {
    if !p.outer_curves.is_empty() &&
      p.outer_curves.all(id => text.contains(id)) &&
      p.region.outer.segs.get(0) is Some(first) {
      let outline = p.region.outer.polyline(1.0e-3)
      loops.push({
        profile: i,
        outline,
        bounds: outline.bounds(),
        area: p.region.outer.signed_area().abs(),
        probe: first.mid(),
      })
    }
  }
  for i, l in loops {
    let mut depth = 0
    for j, other in loops {
      if j != i &&
        other.area > l.area &&
        other.bounds.contains(l.probe) &&
        other.outline.contains(l.probe) {
        depth += 1
      }
    }
    counters[l.profile] = depth % 2 == 1
  }
  counters
}
