// Ported from crates/engine/src/mesh_lines/projection.rs: the triangles that cover a projected
// edge, and the merging of collinear stretches. Sketch curves and perspective views aren't here:
// a drawing's views have neither.

///|
/// What drew a line: a placement, and its edge or a silhouette on one of its faces.
#derive(Eq)
priv struct Owner {
  /// The body placed, by its index among those of the view.
  placement : Int32
  silhouette : Bool
  /// The edge's number, or the face's.
  index : Int32
}

///|
/// Placements in order, each with its edges before its silhouettes.
fn Owner::order(self : Owner, other : Owner) -> Int32 {
  if self.placement != other.placement {
    return self.placement.compare(other.placement)
  }
  if self.silhouette != other.silhouette {
    return if self.silhouette { 1 } else { -1 }
  }
  self.index.compare(other.index)
}

///|
/// A straight stretch on the view's plane.
priv struct FlatLine {
  a : Vec2
  mut b : Vec2
  hidden : Bool
  owner : Owner
  /// Another source lay on this stretch too, and this one's owner drew it.
  mut covered : Bool
  /// How near the viewer its middle lies: of the sources on one stretch, the nearest draws it.
  depth : Double
}

///|
/// A range of fractions along a line, narrowed by one inequality after another.
priv struct Within {
  mut lo : Double
  mut hi : Double
}

///|
/// Narrows the range to where the linear function that is `f0` at 0 and `f1` at 1 isn't negative;
/// false when nothing is left.
fn Within::clip(self : Within, f0 : Double, f1 : Double) -> Bool {
  if f0 < 0.0 && f1 < 0.0 {
    return false
  }
  if (f0 < 0.0) != (f1 < 0.0) {
    let at = f0 / (f0 - f1)
    if f0 < 0.0 {
      self.lo = fmax(self.lo, at)
    } else {
      self.hi = fmin(self.hi, at)
    }
  }
  self.hi > self.lo
}

///|
/// The part of the line from `a` to `b` that the triangle `p q r` covers: over it on the view, and
/// further from the viewer by more than `eps`.
fn occluded(
  a : Vec3,
  b : Vec3,
  p : Vec3,
  q : Vec3,
  r : Vec3,
  eps : Double,
) -> Within? {
  let area = (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
  if area.abs() < 1.0e-20 {
    return None
  }
  let sign = signum(area)
  let span : Within = { lo: 0.0, hi: 1.0, }
  let side = (u : Vec3, v : Vec3, w : Vec3) => {
    ((v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x)) * sign
  }
  if !span.clip(side(p, q, a), side(p, q, b)) ||
    !span.clip(side(q, r, a), side(q, r, b)) ||
    !span.clip(side(r, p, a), side(r, p, b)) {
    return None
  }
  let depth = (w : Vec3) => {
    let s = ((w.x - p.x) * (r.y - p.y) - (w.y - p.y) * (r.x - p.x)) / area
    let u = ((q.x - p.x) * (w.y - p.y) - (q.y - p.y) * (w.x - p.x)) / area
    p.z + s * (q.z - p.z) + u * (r.z - p.z) - w.z - eps
  }
  if span.clip(depth(a), depth(b)) {
    Some(span)
  } else {
    None
  }
}

///|
/// The nearest whole number, halves away from zero.
fn whole(v : Double) -> Double {
  let down = v.abs().floor()
  let up = if v.abs() - down >= 0.5 { down + 1.0 } else { down }
  if v < 0.0 {
    -up
  } else {
    up
  }
}

///|
fn order_of(a : Double, b : Double) -> Int32 {
  if a < b {
    -1
  } else if a > b {
    1
  } else {
    0
  }
}

///|
/// Where a stretch starts or ends along its line.
priv struct LineEvent {
  at : Double
  owner : Owner
  visible : Int32
  hidden : Int32
  depth : Double
}

///|
/// How many visible and hidden stretches of an owner lie here, and the nearest of their depths.
priv struct ActiveOwner {
  owner : Owner
  mut visible : Int32
  mut hidden : Int32
  mut depth : Double
}

///|
/// The owner of those with a stretch of this visibility here that draws it: the nearest, a later
/// one only when it is nearer by more than `eps`.
fn nearest_owner(
  active : Array[ActiveOwner],
  hidden : Bool,
  eps : Double,
) -> ActiveOwner? {
  let mut best : ActiveOwner? = None
  for one in active {
    if (if hidden { one.hidden } else { one.visible }) <= 0 {
      continue
    }
    match best {
      Some(near) if one.depth <= near.depth + eps => ()
      _ => best = Some(one)
    }
  }
  best
}

///|
/// Collinear stretches merged, the visible ones first: a stretch belongs to its nearest visible
/// owner, else its nearest hidden one, and ends where that changes; the others there count as
/// covered.
fn merge_lines(lines : Array[FlatLine], eps : Double) -> Array[FlatLine] {
  // Lines of one direction and offset, to rounding, are one line.
  let dirs = lines.map(line => {
    let delta = line.b - line.a
    let dir = delta.scale(1.0 / delta.len())
    if (dir.x.abs() > 1.0e-8 && dir.x < 0.0) ||
      (dir.x.abs() <= 1.0e-8 && dir.y < 0.0) {
      dir.scale(-1.0)
    } else {
      dir
    }
  })
  let keys = lines.mapi((i, line) => {
    let dir = dirs[i]
    (
      whole(dir.x / 1.0e-8),
      whole(dir.y / 1.0e-8),
      whole(cross2(dir, line.a) / eps),
    )
  })
  let order = Array::makei(lines.length(), i => i)
  order.sort_by((i, j) => {
    let (a, b) = (keys[i], keys[j])
    let by = order_of(a.0, b.0)
    let by = if by != 0 { by } else { order_of(a.1, b.1) }
    let by = if by != 0 { by } else { order_of(a.2, b.2) }
    if by != 0 {
      by
    } else {
      i.compare(j)
    }
  })
  let result : Array[FlatLine] = []
  let mut from = 0
  while from < order.length() {
    let mut to = from + 1
    while to < order.length() && keys[order[to]] == keys[order[from]] {
      to += 1
    }
    let origin = lines[order[from]].a
    let dir = dirs[order[from]]
    let events : Array[LineEvent] = []
    for k in from..<to {
      let line = lines[order[k]]
      let (a, b) = ((line.a - origin).dot(dir), (line.b - origin).dot(dir))
      let (v, h) = if line.hidden { (0, 1) } else { (1, 0) }
      let { owner, depth, .. } = line
      events.push({ at: fmin(a, b), owner, visible: v, hidden: h, depth, })
      events.push({ at: fmax(a, b), owner, visible: -v, hidden: -h, depth, })
    }
    merge_along(origin, dir, events, eps, result)
    from = to
  }
  result
}

///|
/// The stretches of one line, from where they start and end along it.
fn merge_along(
  origin : Vec2,
  dir : Vec2,
  events : Array[LineEvent],
  eps : Double,
  result : Array[FlatLine],
) -> Unit {
  let order = Array::makei(events.length(), i => i)
  order.sort_by((i, j) => {
    let by = order_of(events[i].at, events[j].at)
    if by != 0 {
      by
    } else {
      i.compare(j)
    }
  })
  // In the owners' order.
  let active : Array[ActiveOwner] = []
  let mut last = 0.0
  let mut path : FlatLine? = None
  for i in order {
    let event = events[i]
    if event.at - last > eps {
      let drawn = match nearest_owner(active, false, eps) {
        Some(one) => Some((one, false))
        None =>
          match nearest_owner(active, true, eps) {
            Some(one) => Some((one, true))
            None => None
          }
      }
      match drawn {
        Some((one, hidden)) => {
          let a = origin + dir.scale(last)
          let b = origin + dir.scale(event.at)
          let covered = active.length() > 1
          match path {
            Some(p) if p.hidden == hidden &&
              p.owner == one.owner &&
              p.b.dist(a) <= eps => {
              p.b = b
              p.covered = p.covered || covered
            }
            _ => {
              if path is Some(p) {
                result.push(p)
              }
              path = Some({
                a,
                b,
                hidden,
                owner: one.owner,
                covered,
                depth: one.depth,
              })
            }
          }
        }
        None => {
          if path is Some(p) {
            result.push(p)
          }
          path = None
        }
      }
    }
    let mut at = 0
    while at < active.length() && active[at].owner.order(event.owner) < 0 {
      at += 1
    }
    if !(active.get(at) is Some(one) && one.owner == event.owner) {
      active.insert(at, {
        owner: event.owner,
        visible: 0,
        hidden: 0,
        depth: @double.neg_infinity,
      })
    }
    let one = active[at]
    one.visible += event.visible
    one.hidden += event.hidden
    one.depth = fmax(one.depth, event.depth)
    if one.visible == 0 && one.hidden == 0 {
      active.remove(at) |> ignore
    }
    last = event.at
  }
  if path is Some(p) {
    result.push(p)
  }
}
