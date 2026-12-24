// Ends of the drawn curves where a region can fail to close, from `crates/sketch/src/ends.rs`.
// An end is tied when it is another curve's end too, is joined to one by a constraint, or is
// held on a curve. An open end touches nothing; an untied one touches a curve only as it lies.

///|
/// How close an end has to be to another curve to touch it.
const TOUCH : Double = 1.0e-5

///|
/// Most ends looked at: a larger sketch has none reported.
const MOST_ENDS : Int32 = 100000

///|
/// An end that touches another curve's end, or a curve between its ends, without being tied.
pub(all) enum Touch {
  End(Int32, end~ : Int32)
  Side(Int32, curve~ : Int32)
}

///|
pub fn Touch::point(self : Touch) -> Int32 {
  match self {
    End(p, ..) | Side(p, ..) => p
  }
}

///|
/// Points where a drawn curve ends, by index.
pub struct LooseEnds {
  open : Array[Int32]
  untied : Array[Touch]
}

///|
fn drawn(c : @sketch.Curve) -> Bool {
  !(c.construction || c.centerline || c.infinite)
}

///|
fn drawn_pieces(sk : @sketch.Sketch, c : Int32) -> Array[@values.Seg2] {
  let exact = sk.exact_pieces(c)
  if !exact.is_empty() {
    return exact
  }
  let path = sk.polyline(c)
  Array::makei((path.length() - 1).max(0), i => Line(a=path[i], b=path[i + 1]))
}

///|
/// The left, right, bottom and top of a box around a piece.
fn reach(seg : @values.Seg2) -> (Double, Double, Double, Double) {
  let points = match seg {
    Line(a~, b~) => [a, b]
    Arc(center~, radius~, ..) => {
      let r = @values.vec2(radius.abs(), radius.abs())
      [center - r, center + r]
    }
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
    Conic(a~, apex~, b~, ..) => [a, apex, b]
    Bezier(points) => points
  }
  let out = [
    @double.infinity, @double.neg_infinity, @double.infinity, @double.neg_infinity,
  ]
  for p in points {
    out[0] = out[0].min(p.x)
    out[1] = out[1].max(p.x)
    out[2] = out[2].min(p.y)
    out[3] = out[3].max(p.y)
  }
  (out[0], out[1], out[2], out[3])
}

///|
/// The open and the untied ends of the lines, arcs and open splines drawn in the sketch, but
/// not of those that follow a body or are letters.
pub fn loose_ends(sk : @sketch.Sketch) -> LooseEnds {
  let n = sk.points.length()
  let place = Array::makei(n, i => i)
  for c in sk.constraints {
    if c.kind is Coincident(p~, q~) {
      @union_find.union(place, p, q)
    }
  }
  let at = (p : Int32) => @union_find.find(place, p)
  let count = Array::make(n, 0)
  let held = Array::make(n, false)
  let ends : Array[(Int32, Int32)] = []
  for i, c in sk.curves {
    guard drawn(c) && c.kind.ends() is Some((a, b)) else { continue }
    count[at(a)] += 1
    count[at(b)] += 1
    let speck = c.kind is Line(..) &&
      (sk.points[a].pos - sk.points[b].pos).len() <= TOUCH
    if c.link is None && !speck {
      ends.push((a, i))
      if a != b {
        ends.push((b, i))
      }
    }
  }
  if ends.length() > MOST_ENDS {
    return { open: [], untied: [], }
  }
  // Held on a curve, but just past its end: that ties it only where a region closes there.
  let mut closed : Set[String]? = None
  let past : Array[(Int32, Int32)] = []
  for c in sk.constraints {
    let (p, on) = match c.kind {
      PointOnCurve(p~, c~) | PointAlong(p~, c~, ..) | Midpoint(p~, l=c) =>
        (p, c)
      _ => continue
    }
    guard drawn(sk.curves[on]) && count[at(p)] == 1 && !held[at(p)] else {
      continue
    }
    let here = sk.points[p].pos
    if drawn_pieces(sk, on).any(s => {
        @profile.Seg2Geom::distance_to(s, here) <= TOUCH
      }) {
      held[at(p)] = true
    } else {
      past.push((p, on))
    }
  }
  for one in past {
    let (p, on) = one
    guard !held[at(p)] else { continue }
    let ids = match closed {
      Some(ids) => ids
      None => {
        let ids = Set([])
        for profile in @regions.find_profiles(sk) {
          for id in profile.curve_ids() {
            ids.insert(id)
          }
        }
        closed = Some(ids)
        ids
      }
    }
    // The one curve that ends there and the one it is held on.
    if ids.contains(sk.curves[on].id) &&
      ends.any(e => at(e.0) == at(p) && ids.contains(sk.curves[e.1].id)) {
      held[at(p)] = true
    }
  }
  let free : Array[(Int32, Int32, @values.Vec2)] = []
  for e in ends {
    let (p, c) = e
    if count[at(p)] < 2 && !held[at(p)] {
      free.push((p, c, sk.points[p].pos))
    }
  }
  if free.is_empty() {
    return { open: [], untied: [], }
  }
  free.sort_by((a, b) => a.2.x.compare(b.2.x))
  let touch : Array[Touch?] = Array::make(free.length(), None)
  for i, c in sk.curves {
    guard drawn(c) else { continue }
    for seg in drawn_pieces(sk, i) {
      let (left, right, bottom, top) = reach(seg)
      // The first free end that is not left of the piece.
      let mut from = 0
      let mut to = free.length()
      while from < to {
        let middle = (from + to) / 2
        if free[middle].2.x < left - TOUCH {
          from = middle + 1
        } else {
          to = middle
        }
      }
      for k = from; k < free.length() && free[k].2.x <= right + TOUCH; k = k + 1 {
        let (p, own, here) = free[k]
        if here.y < bottom - TOUCH ||
          here.y > top + TOUCH ||
          touch[k] is Some(End(_, ..)) {
          continue
        }
        let other = if c.kind.ends() is Some((a, b)) {
          [a, b]
          .iter()
          .find_first(q => q != p && (sk.points[q].pos - here).len() <= TOUCH)
        } else {
          None
        }
        if other is Some(q) {
          touch[k] = Some(End(p, end=q))
        } else if i != own &&
          @profile.Seg2Geom::distance_to(seg, here) <= TOUCH &&
          touch[k] is None {
          touch[k] = Some(Side(p, curve=i))
        }
      }
    }
  }
  // Free ends that touch each other are one place: each is tied to its first.
  let index : Map[Int32, Int32] = Map([])
  for k, f in free {
    index[f.0] = k
  }
  let group = Array::makei(free.length(), k => k)
  for k, t in touch {
    if t is Some(End(_, end=q)) && index.get(q) is Some(j) {
      @union_find.union(group, k, j)
    }
  }
  let first : Map[Int32, Int32] = Map([])
  for k, f in free {
    let root = @union_find.find(group, k)
    first[root] = first.get(root).unwrap_or(f.0).min(f.0)
  }
  let open = []
  let untied = []
  for k, f in free {
    let p = f.0
    guard touch[k] is Some(t) else {
      if !open.contains(p) {
        open.push(p)
      }
      continue
    }
    let anchor = first.get(@union_find.find(group, k)).unwrap_or(p)
    if untied.any((u : Touch) => u.point() == p) {
      continue
    }
    if anchor != p {
      untied.push(End(p, end=anchor))
    } else if !(t is End(_, end=q) && index.contains(q)) {
      untied.push(t)
    }
  }
  open.sort()
  untied.sort_by((a, b) => a.point().compare(b.point()))
  { open, untied, }
}

///|
/// Tie every end that only touches, or the one at the point `only`.
pub fn tie_ends(
  sk : @sketch.Sketch,
  only? : Int32,
) -> Array[String] raise Refused {
  let added = []
  for t in loose_ends(sk).untied {
    guard only is None || only == Some(t.point()) else { continue }
    let kind : @sketch.ConstraintKind = match t {
      End(p, end=q) => Coincident(p~, q~)
      Side(p, curve=c) => PointOnCurve(p~, c~)
    }
    added.push(asked(() => sk.add_constraint(kind)))
  }
  added
}
