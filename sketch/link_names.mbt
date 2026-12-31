// The order of a link's curves in a new reading where only some of them have names. Ported from
// `order_by_partial_names` in `crates/sketch/src/link.rs`.

///|
/// Which curves end where, each with how: at its start or its end for an arc, 2 for the others.
priv struct Incidence {
  curves : Array[LCurve]
  at : Map[Int32, Array[(Int32, Int32)]]
}

///|
fn Incidence::of(curves : Array[LCurve]) -> Incidence {
  let at : Map[Int32, Array[(Int32, Int32)]] = Map([])
  let add = (p : Int32, k : Int32, role : Int32) => {
    match at.get(p) {
      Some(there) => there.push((k, role))
      None => at[p] = [(k, role)]
    }
  }
  for k, c in curves {
    if c.open_ends() is Some((a, b)) {
      let arc = c is Arc(_, _, _)
      add(a, k, if arc { 0 } else { 2 })
      if b != a {
        add(b, k, if arc { 1 } else { 2 })
      }
    }
  }
  { curves, at, }
}

///|
/// What meets the ends of curve `k` of what is matched already, by the numbers `known` gives, as a text
/// that is the same whichever end comes first. `None` where nothing does.
fn Incidence::signature(
  self : Incidence,
  k : Int32,
  known : (Int32) -> Int32,
) -> String? {
  guard self.curves[k].open_ends() is Some((a, b)) else { return None }
  let at = (p : Int32) => {
    let met = self.at
      .get(p)
      .unwrap_or([])
      .filter_map(x => {
        let i = if x.0 == k { -1 } else { known(x.0) }
        if i >= 0 {
          Some(i * 3 + x.1)
        } else {
          None
        }
      })
    met.sort()
    met.map(x => x.to_string()).join(" ")
  }
  let (x, y) = (at(a), at(b))
  if x == "" && y == "" {
    return None
  }
  let shape = self.curves[k].shape()
  Some(
    if x.compare(y) <= 0 {
      "\{shape}:\{x}/\{y}"
    } else {
      "\{shape}:\{y}/\{x}"
    },
  )
}

///|
/// The pairs of an old and a new thing where each wants the other alone.
fn clear_pairs(wants : Array[(Int32, Int32)]) -> Array[(Int32, Int32)] {
  let count : Map[Int32, Int32] = Map([])
  for pair in wants {
    count[pair.1] = count.get(pair.1).unwrap_or(0) + 1
  }
  wants.filter(pair => count.get(pair.1) == Some(1))
}

///|
/// Which piece of `geom` each curve of the link is, and the layout in that order: by name, those
/// without one by what they meet, and what is left by being exactly where it was. `None` where one
/// name is missing or there twice, or a curve can't be told.
fn Sketch::order_by_partial_names(
  self : Sketch,
  id : String,
  stored : Array[String],
  geom : Array[LinkGeom],
  names : Array[String],
) -> (Array[Int32], LinkLayout)? {
  let n = geom.length()
  if n == 0 || n > 512 {
    return None
  }
  let old_by_name = name_places(stored)
  let new_by_name = name_places(names)
  if old_by_name.is_empty() ||
    old_by_name.length() != new_by_name.length() ||
    old_by_name.values().any(i => i < 0) {
    return None
  }
  guard self.link(id) is Some({ kind, .. }) else { return None }
  let lay = link_layout(geom, kind) catch { _ => return None }
  let points = self.link_points(id)
  guard lay.curves.length() == n &&
    lay.lone.is_empty() &&
    self.link_as_made(self.link_curves(id), points) is Some(cur) else {
    return None
  }
  let order = Array::make(n, -1)
  let back = Array::make(n, -1)
  let set = (i : Int32, j : Int32) => {
    order[i] = j
    back[j] = i
  }
  for name, i in old_by_name {
    guard new_by_name.get(name) is Some(j) && j >= 0 else { return None }
    set(i, j)
  }
  let old_ends = Incidence::of(cur)
  let new_ends = Incidence::of(lay.curves)
  let mut progress = true
  while progress {
    progress = false
    let there : Map[String, Array[Int32]] = Map([])
    for j in 0..<n {
      if back[j] < 0 && new_ends.signature(j, k => back[k]) is Some(met) {
        match there.get(met) {
          Some(l) => l.push(j)
          None => there[met] = [j]
        }
      }
    }
    let wants = []
    for i in 0..<n {
      if order[i] < 0 &&
        old_ends.signature(i, k => if order[k] >= 0 { k } else { -1 })
        is Some(met) &&
        there.get(met) is Some([j]) {
        wants.push((i, j))
      }
    }
    for pair in clear_pairs(wants) {
      set(pair.0, pair.1)
      progress = true
    }
  }
  if order.contains(-1) {
    let old = placed(cur, points.map(p => self.points[p].pos))
    let new = placed(lay.curves, lay.pts)
    let wants = []
    for i in 0..<n {
      if order[i] < 0 {
        let same = Array::makei(n, j => j).filter(j => {
          back[j] < 0 && exact_curve(old[i], new[j])
        })
        if same is [j] {
          wants.push((i, j))
        }
      }
    }
    for pair in clear_pairs(wants) {
      set(pair.0, pair.1)
    }
  }
  if order.contains(-1) {
    return None
  }
  Some((order, { ..lay, curves: order.map(j => lay.curves[j]), }))
}
