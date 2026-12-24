// `crates/sketch/src/profiles.rs`: nesting the loops of every island into profiles
// (`assemble`), and telling two regions of one boundary (`same_region`).

///|
/// A loop with the component it belongs to: its island, and the component there.
priv struct Placed {
  lp : IslandLoop
  island : Int32
  probe : @values.Vec2
}

///|
fn Placed::apart(self : Placed, o : Placed) -> Bool {
  self.island != o.island || self.lp.comp != o.lp.comp
}

///|
/// Nest the loops of every island into profiles: a loop inside a loop of another connected
/// component (from any island) becomes a hole of the innermost one containing it.
fn assemble(d : Drawing, islands : Array[Island]) -> Array[Profile] {
  // The loops in the order one search over the whole sketch finds them, so ties in nesting and
  // ordering go the same way: whole circles in sketch order, then the traced faces in the order
  // of their first edge (edges follow the curves in sketch order).
  let all : Array[Placed] = []
  for island, found in islands {
    for lp in found.loops {
      let probe = match lp.lp.segs {
        [first, ..] => first.mid()
        [] => @values.vec2_zero
      }
      all.push({ lp, island, probe, })
    }
  }
  stable_sort(all, (a, b) => a.lp.key.compare(b.lp.key))
  let parent_of = if all.any(l => !is_finite(l.lp.area)) {
    parents_by_scan(all)
  } else {
    parents_by_sweep(all)
  }
  let kids_of : Array[Array[Int32]] = Array::makei(all.length(), _ => [])
  for k, p in parent_of {
    if p is Some(p) {
      kids_of[p].push(k)
    }
  }
  let index : Map[String, Int32] = Map([])
  for i, c in d.curves {
    index[c.id] = i
  }
  let keyed : Array[(Int32, Profile)] = []
  for i, placed in all {
    let l = placed.lp
    // A loop drawn twice on top of itself is one hole of the loop around it, not two (#10521):
    // of kids with the same boundary only the first stays.
    let kids = without_repeated_loops(kids_of[i], all).0
    let region : @values.Region2 = {
      outer: l.lp.ccw(),
      holes: kids.map(k => all[k].lp.lp.ccw().reversed()),
    }
    let complete_holes = if kids.all(k => all[k].lp.complete is Some(_)) {
      let holes = kids.filter_map(k => all[k].lp.complete)
      stable_sort(holes, ids_cmp)
      Some(holes)
    } else {
      None
    }
    let mut first_curve = d.curves.length()
    for id in l.ids {
      if index.get(id) is Some(ci) && ci < first_curve {
        first_curve = ci
      }
    }
    keyed.push(
      (
        first_curve,
        {
          region,
          outer_curves: l.ids,
          outer_alternates: l.alternates,
          hole_curves: kids.map(k => all[k].lp.ids.copy()),
          area: region.area(),
          centroid: region.centroid(),
          complete_outer: l.complete,
          complete_holes,
          hull: None,
          outline: None,
        },
      ),
    )
  }
  stable_sort(keyed, (a, b) => {
    let c = a.0.compare(b.0)
    if c != 0 {
      c
    } else {
      total_cmp(b.1.area, a.1.area)
    }
  })
  keyed.map(k => k.1)
}

///|
/// The smallest loop of another component around each loop, looking at every pair: for areas
/// that are not all finite.
fn parents_by_scan(all : Array[Placed]) -> Array[Int32?] {
  all.mapi((i, l) => {
    let mut best : Int32? = None
    for j, o in all {
      if i == j ||
        !l.apart(o) ||
        o.lp.area <= l.lp.area ||
        !o.lp.bounds.contains(l.probe) ||
        (best is Some(b) && o.lp.area >= all[b].lp.area) {
        continue
      }
      if o.lp.poly.contains(l.probe) {
        best = Some(j)
      }
    }
    best
  })
}

///|
/// The smallest loop of another component around each loop. Sweep along x while keeping active
/// loops sorted by (area, index) so the first containing match with a greater area is the exact
/// innermost parent (ties broken by smallest index). Cached loop polylines avoid sampling again
/// during containment tests.
fn parents_by_sweep(all : Array[Placed]) -> Array[Int32?] {
  let parent_of : Array[Int32?] = Array::make(all.length(), None)
  let box_order = []
  let probe_order = []
  for i, l in all {
    if !l.lp.bounds.is_empty() {
      box_order.push(i)
    }
    if l.probe.is_finite() {
      probe_order.push(i)
    }
  }
  stable_sort(box_order, (a, b) => {
    total_cmp(all[a].lp.bounds.min.x, all[b].lp.bounds.min.x)
  })
  stable_sort(probe_order, (a, b) => total_cmp(all[a].probe.x, all[b].probe.x))
  let active : Array[Int32] = []
  let mut next_box = 0
  for i in probe_order {
    let l = all[i]
    let probe = l.probe
    active.retain(j => all[j].lp.bounds.max.x >= probe.x)
    while next_box < box_order.length() {
      let j = box_order[next_box]
      let o = all[j].lp
      if !(o.bounds.min.x <= probe.x) {
        break
      }
      next_box += 1
      if o.bounds.max.x >= probe.x {
        let at = partition_point(active, k => {
          let c = total_cmp(all[k].lp.area, o.area)
          c < 0 || (c == 0 && k < j)
        })
        active.insert(at, j)
      }
    }
    for
      at in partition_point(active, j => all[j].lp.area <= l.lp.area)..<active.length() {
      let j = active[at]
      let o = all[j]
      if i == j ||
        !l.apart(o) ||
        !(o.lp.bounds.min.y <= probe.y && probe.y <= o.lp.bounds.max.y) {
        continue
      }
      if o.lp.poly.contains(probe) {
        parent_of[i] = Some(j)
        break
      }
    }
  }
  parent_of
}

///|
/// `kids` (indices, in order) with each whose loop repeats an earlier one's boundary left out,
/// and how many pairs of loops were compared. Only loops of nearly equal area whose boxes meet
/// are compared, so a long list stays cheap.
fn without_repeated_loops(
  kids : Array[Int32],
  all : Array[Placed],
) -> (Array[Int32], Int32) {
  if kids.length() < 2 {
    return (kids, 0)
  }
  let by_area = kids.copy()
  stable_sort(by_area, (a, b) => total_cmp(all[a].lp.area, all[b].lp.area))
  let areas = by_area.map(k => all[k].lp.area)
  // Each loop once, in area order: as compared (counter-clockwise), its size and its box.
  let loops = by_area.map(k => {
    let l = all[k].lp.lp
    let size = perimeter(l.segs)
    let outer = l.ccw()
    // Every point `same_region` measures on it, grown by twice its tolerance.
    let reach = @geom.segs_reach(outer.segs, 2.0 * (1.0e-7 * (1.0 + size))).map(r => @geom.Aabb2::{
        min: r.0,
        max: r.1,
      },
    )
    (@values.Region2::{ outer, holes: [], }, size, reach)
  })
  let tree = Bvh::new(loops.map(l => l.2.unwrap_or(@geom.aabb2_empty)))
  // Loops without a box are compared with every other.
  let unboxed = []
  for n, l in loops {
    if l.2 is None {
      unboxed.push(n)
    }
  }
  let all_finite = areas.all(is_finite)
  let dropped : @hashset.HashSet[Int32] = @hashset.HashSet([])
  let mut checks = 0
  for n, k in by_area {
    let (rk, size, reach) = loops[n]
    let tol = 1.0e-7 * (1.0 + size)
    let ak = areas[n]
    let close = (aj : Double) => (ak - aj).abs() <= tol * (1.0 + size)
    // The loops just before this one in area order that are as large within the tolerance:
    // positions `lo..n`. With finite areas the ones that are not form a prefix.
    let lo = if all_finite {
      let mut a = 0
      let mut b = n
      while a < b {
        let mid = a + (b - a) / 2
        if close(areas[mid]) {
          b = mid
        } else {
          a = mid + 1
        }
      }
      a
    } else {
      let mut a = n
      while a > 0 && close(areas[a - 1]) {
        a -= 1
      }
      a
    }
    if lo == n {
      continue
    }
    // Of those, the ones that can match: a loop within `tol` of this one has its box meet this
    // one's (each grown by twice its own tolerance), so the others are left out.
    let near = []
    match reach {
      Some(b) => {
        tree.visit(b, j => {
          if j >= lo && j < n && loops[j].2 is Some(c) && c.meets(b) {
            near.push(j)
          }
        })
        for j in unboxed {
          if j >= lo && j < n {
            near.push(j)
          }
        }
      }
      None =>
        for j in lo..<n {
          near.push(j)
        }
    }
    // Nearest in area order first, as a scan back from this one meets them.
    near.sort()
    for at in near.length()>..0 {
      let m = near[at]
      let j = by_area[m]
      if dropped.contains(j) {
        continue
      }
      checks += 1
      if same_region(rk, loops[m].0, tol) {
        // The one listed first stays.
        dropped.insert(if k > j { k } else { j })
        break
      }
    }
  }
  (kids.filter(k => !dropped.contains(k)), checks)
}

///|
/// Whether two regions have the same boundary within `tol`: the same outer loop and the same
/// holes, whichever segment each loop starts with.
fn same_region(a : @values.Region2, b : @values.Region2, tol : Double) -> Bool {
  let on = (p : @values.Vec2, l : @values.Loop2) => {
    l.segs.any(s => s.point_at(s.closest_param(p)).dist(p) <= tol)
  }
  // Each loop's corners and segment middles lie on the other loop.
  let covers = (x : @values.Loop2, y : @values.Loop2) => {
    x.segs.all(s => on(s.start(), y) && on(s.mid(), y))
  }
  let same_loop = (x : @values.Loop2, y : @values.Loop2) => {
    (x.signed_area().abs() - y.signed_area().abs()).abs() <=
    tol * (1.0 + perimeter(x.segs)) &&
    covers(x, y) &&
    covers(y, x)
  }
  a.holes.length() == b.holes.length() &&
  same_loop(a.outer, b.outer) &&
  a.holes.all(h => b.holes.any(g => same_loop(h, g)))
}
