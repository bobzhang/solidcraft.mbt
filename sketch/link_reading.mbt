// Taking a new reading of a link in. Ported from `update_link_read` in `crates/sketch/src/link.rs`.

///|
/// What a link's source is read as now.
priv struct LinkReading {
  geom : Array[LinkGeom]
  /// The pieces are in the order of the link's curves, by the names of their edges.
  in_name_order : Bool
  /// Pairs of a curve of the link and a piece that are the same edge.
  identities : Array[(Int32, Int32)]
  /// These pairs are by the faces of a section.
  by_face : Bool
  /// The layout of `geom`, where it is known.
  lay : LinkLayout?
  /// It is a new source, picked on purpose: an outline that can't be matched is made again.
  picked : Bool
}

///|
const UNSURE : String = "projected face boundary identity is ambiguous; last geometry retained: pick the face again to update the projection"

///|
fn Sketch::lose_link(
  self : Sketch,
  id : String,
  why : String,
) -> Unit raise SketchError {
  self.set_link_lost(id, true)
  raise Invalid(why)
}

///|
/// Take a new reading of link `id` in. What was done, and for each of its curves now the piece that it
/// is, where that is known.
fn Sketch::update_link_read(
  self : Sketch,
  id : String,
  reading : LinkReading,
) -> (LinkUpdate, Array[Int32]?) raise SketchError {
  guard self.link(id) is Some(link) else { raise Unknown(id) }
  let { geom, in_name_order, identities, by_face, picked, .. } = reading
  let pieces = geom.length()
  // As the sketch holds what it reads otherwise today.
  let partition = self.saved_circle_partition(id, geom)
  let geom = partition.unwrap_or(geom)
  let halves = self.saved_halves(id, geom)
  let split = if halves is None &&
    identities.is_empty() &&
    link.kind is Project &&
    link.is_whole_outline() &&
    link.words("curve_edges").is_empty() {
    self.saved_arc_split(id, geom)
  } else {
    None
  }
  let geom = match (halves, split) {
    (Some(l), _) | (_, Some(l)) => l
    _ => geom
  }
  let arcs = self.saved_arcs(id, geom)
  let geom = arcs.unwrap_or(geom)
  let lay = match reading.lay {
    Some(lay) if halves is None && split is None && arcs is None => lay
    _ => link_layout(geom, link.kind)
  }
  let one_for_one = partition is None &&
    split is None &&
    halves is None &&
    lay.curves.length() == pieces &&
    lay.lone.is_empty()
  let read = (map : Array[Int32]) => if one_for_one { Some(map) } else { None }
  let in_order = () => read(Array::makei(lay.curves.length(), i => i))
  let kept = { rebuilt: false, dropped: [], }
  let plain = (l : Array[LCurve]) => {
    l.all(c => c is (Line(_, _) | Arc(_, _, _) | Circle(_, _)))
  }
  if link.is_whole_outline() &&
    lay.lone.is_empty() &&
    lay.curves.length() <= 512 &&
    lay.pts.length() <= 512 &&
    plain(lay.curves) &&
    !on_one_line(lay.curves, lay.pts) &&
    boundaries(lay.curves, lay.pts) is None {
    self.lose_link(
      id, "projected face boundaries cross, touch or have ambiguous topology; last geometry retained: pick the face again to update the projection",
    )
  }
  let curves = self.link_curves(id)
  let points = self.link_points(id)
  let n = points.length()
  let old = points.map(p => self.points[p].pos)
  let cur = self.link_as_made(curves, points)
  let (order, place) = lay.first_uses()
  let new = lay.curves.map(c => c.renumbered(i => place[i]))
  // The same curves over the same points, in the same order.
  let same = cur is Some(cur) &&
    cur.length() == new.length() &&
    order.length() == n &&
    Array::makei(cur.length(), i => cur[i].same_points(new[i])).all(x => x) &&
    !(by_face && one_for_one)
  self.set_link_lost(id, false)
  let move_points = (map : Array[Int32]) => {
    for k, li in map {
      self.points[points[k]].pos = lay.pts[li]
    }
  }
  let take_curves = (map : (Int32) -> Int32) => {
    for k, c in curves {
      self.take_values(c, lay.curves[map(k)])
    }
  }
  // The same geometry in another order or direction is no change: the pieces of an edge can be numbered
  // afresh, so where they are decides before their names do.
  let mut geometric = None
  if cur is Some(cur) && lay.lone.is_empty() {
    let was = placed(cur, old)
    let now = placed(lay.curves, lay.pts)
    geometric = same_geometry(was, now)
    if (n == lay.pts.length() && geometric is Some(_)) ||
      only_stations_gone(was, now) {
      if same && n == lay.pts.length() && n == order.length() {
        let near = (agree : (@values.Vec2, @values.Vec2) -> Bool) => {
          Array::makei(n, k => agree(old[k], lay.pts[order[k]])).all(x => x)
        }
        if near(near_point) {
          // At a corner where loops meet, what a later step makes of it hangs on digits below any
          // tolerance: points that agree stay as they were saved.
          let keep = meets_at_corner(lay.curves, lay.pts.length()) &&
            near((p, q) => p.dist(q) <= MERGE_TOL)
          if !keep {
            move_points(order)
          }
          take_curves(k => k)
        }
      }
      return (
        kept,
        if same {
          in_order()
        } else {
          match geometric {
            Some(map) => read(map)
            None => None
          }
        },
      )
    }
  }
  let mut same_order_agrees = same &&
    (n > 512 || curves.length() > 512) &&
    link.is_closed_outline() &&
    cur is Some(cur) &&
    same_numbers(cur, new) &&
    ordered_nearby_points(old, order.map(i => lay.pts[i]), SAME_TOL, 4000000)
  let mut ambiguous = false
  if cur is Some(cur) &&
    n == lay.pts.length() &&
    cur.length() == lay.curves.length() &&
    n <= 512 &&
    cur.length() <= 512 {
    let outline = link.is_whole_outline() &&
      plain(cur) &&
      plain(lay.curves) &&
      lay.lone.is_empty() &&
      !on_one_line(cur, old) &&
      !on_one_line(lay.curves, lay.pts)
    let by_name = in_name_order && one_for_one
    let roles = if outline {
      loop_roles(cur, old, lay.curves, lay.pts, by_name)
    } else {
      None
    }
    ambiguous = outline && roles is None
    if ambiguous && !picked {
      self.lose_link(id, UNSURE)
    }
    let on_same_loops = (map : Array[Int32]) => {
      match roles {
        Some(roles) => {
          let mut agree = true
          for k, i in map {
            agree = agree && roles.old[k] == roles.fresh[i]
          }
          agree
        }
        None => true
      }
    }
    if by_name && same && roles is Some(_) && on_same_loops(order) {
      same_order_agrees = true
    } else if by_name &&
      named_point_map(cur, old, lay.curves, lay.pts) is Some(map) &&
      on_same_loops(map) {
      move_points(map)
      take_curves(k => k)
      return (kept, in_order())
    } else if !ambiguous {
      let nearness = ReadingNearness::of(cur, old, lay, roles)
      if nearness.points() is Some(map) &&
        nearest_curves(cur, lay.curves, map) is Some(to) &&
        (!by_name || to == Array::makei(to.length(), i => i)) &&
        (
          !(by_face && one_for_one) ||
          identities.all(pair => to[pair.0] == pair.1)
        ) {
        move_points(map)
        take_curves(k => to[k])
        return (kept, read(to))
      }
      // A face that changed by more than that is still the same where it is read in the same order and
      // every point is clearly nearest to where it was, among those that lines leave the same ways.
      same_order_agrees = same &&
        roles is Some(_) &&
        nearness.keeps_order(order)
    }
  }
  // Curves alone don't tell a face's outline: its outer side and a hole can have the same ones.
  let unmatched = same && !same_order_agrees && link.is_whole_outline()
  if unmatched && !picked {
    self.lose_link(id, UNSURE)
  }
  if same && !unmatched {
    move_points(order)
    take_curves(k => k)
    return (kept, in_order())
  }
  let constraints = self.constraints.map(c => c.id)
  let dropped = () => {
    let left = Set::from_iter(self.constraints.iter().map(c => c.id))
    constraints.filter(c => !left.contains(c))
  }
  // A face seen edge-on was once two lines on the same two points, one each way: the first one stays.
  if cur is Some([Line(0, 1), Line(1, 0)]) &&
    new is [Line(0, 1)] &&
    lay.lone.is_empty() &&
    n == 2 {
    move_points(order)
    self.remove_curves([curves[1]])
    let dropped = dropped()
    self.release_cut_pieces()
    return ({ rebuilt: true, dropped, }, None)
  }
  let was = curves.filter_map(c => {
    match self.curve_link_geom(c) {
      Some(g) =>
        Some(
          (
            self.placed_curve(c).curve.shape(),
            g.spot(),
            self.curves[c].construction,
          ),
        )
      None => None
    }
  })
  let old_ids = Set::from_iter(curves.iter().map(c => self.curves[c].id))
  let names = match geometric {
    Some(map) => Array::makei(map.length(), i => (i, map[i]))
    None => identities
  }
  // Of a picked face, outer sides only become outer sides; where the loops can't be told apart, nothing
  // is matched.
  let depths = if picked && link.is_closed_outline() && cur is Some(cur) {
    match (loop_depths(cur, old), loop_depths(lay.curves, lay.pts)) {
      (Some(old), Some(fresh)) => Some({ old, fresh, })
      _ => None
    }
  } else {
    None
  }
  self.rebuild_link(
    id,
    lay,
    points,
    curves,
    if depths is Some(_) || !(ambiguous || unmatched) {
      cur
    } else {
      None
    },
    if one_for_one {
      names
    } else {
      []
    },
    by_face && geometric is None,
    depths,
  )
  let dropped = dropped()
  // A new curve is a construction line where the old one of its kind nearest to it was.
  if was.any(w => w.2) && was.length() <= 4096 {
    for c in self.link_curves(id) {
      guard !old_ids.contains(self.curves[c].id) &&
        self.curve_link_geom(c) is Some(g) else {
        continue
      }
      let spot = g.spot()
      let shape = self.placed_curve(c).curve.shape()
      let mut least = @double.infinity
      for w in was {
        if w.0 == shape && w.1.dist(spot) < least {
          least = w.1.dist(spot)
          self.curves[c].construction = w.2
        }
      }
    }
  }
  self.release_cut_pieces()
  ({ rebuilt: true, dropped, }, in_order())
}

///|
/// The same radii and rhos.
fn same_numbers(a : Array[LCurve], b : Array[LCurve]) -> Bool {
  for i, x in a {
    match (x, b[i]) {
      (Circle(_, r), Circle(_, s))
      | (Conic(_, _, _, r), Conic(_, _, _, s))
      | (Ellipse(_, _, r), Ellipse(_, _, s)) => if r != s { return false }
      _ => ()
    }
  }
  true
}

///|
/// How near each point of a new reading is to each old one, within its loops or the whole link, and
/// which are the same to the curves that use them.
priv struct ReadingNearness {
  a : Array[@values.Vec2]
  b : Array[@values.Vec2]
  old : Array[Array[Int32]]
  fresh : Array[Array[Int32]]
  roles : Roles?
}

///|
fn ReadingNearness::of(
  cur : Array[LCurve],
  old : Array[@values.Vec2],
  lay : LinkLayout,
  roles : Roles?,
) -> ReadingNearness {
  let within = (l : Array[@values.Vec2]) => {
    let box = @geom.Aabb2::from_iter(l.iter())
    l.map(p => box.relative(p))
  }
  let (a, b) = match roles {
    Some(roles) => (roles.old_at, roles.fresh_at)
    None => (within(old), within(lay.pts))
  }
  {
    a,
    b,
    old: point_roles(cur, old.length()),
    fresh: point_roles(lay.curves, lay.pts.length()),
    roles,
  }
}

///|
/// The new point nearest to old point `k` among those that are the same to their curves, how far it is,
/// and how far the next one is.
fn ReadingNearness::nearest(
  self : ReadingNearness,
  k : Int32,
  leaving : Bool,
) -> (Int32, Double, Double) {
  let mut best = -1
  let mut least = @double.infinity
  let mut second = @double.infinity
  for i, q in self.b {
    let alike = self.old[k] == self.fresh[i] &&
      (match self.roles {
        Some(r) =>
          r.old[k] == r.fresh[i] &&
          same_lines(r.old_lines.along[k], r.fresh_lines.along[i]) &&
          (
            !leaving ||
            same_leaving(r.old_lines.leaving[k], r.fresh_lines.leaving[i])
          )
        None => true
      })
    if !alike {
      continue
    }
    let d = self.a[k].dist(q)
    if best < 0 || d < least {
      if best >= 0 {
        second = least
      }
      best = i
      least = d
    } else {
      second = fmin(second, d)
    }
  }
  (best, least, second)
}

///|
/// The new point each old one is, where every one is clearly nearest to a near one of its own.
fn ReadingNearness::points(self : ReadingNearness) -> Array[Int32]? {
  let map = []
  let used = Array::make(self.b.length(), false)
  for k in 0..<self.a.length() {
    let (i, d, second) = self.nearest(k, false)
    if i < 0 || !(d < 0.1 && d < second * 0.5) || used[i] {
      return None
    }
    used[i] = true
    map.push(i)
  }
  Some(map)
}

///|
/// Whether the points in the new order are each clearly nearest to the old one in their place.
fn ReadingNearness::keeps_order(
  self : ReadingNearness,
  order : Array[Int32],
) -> Bool {
  for k, i in order {
    let (best, d, second) = self.nearest(k, true)
    if best != i || !(d < second * 0.75) {
      return false
    }
  }
  true
}

///|
/// The new curve each old one is where its points go by `map`; circles about one point by radius.
fn nearest_curves(
  cur : Array[LCurve],
  fresh : Array[LCurve],
  map : Array[Int32],
) -> Array[Int32]? {
  let used = Array::make(fresh.length(), false)
  let out = []
  for k, c in cur {
    let there = Array::makei(fresh.length(), j => j).filter(j => {
      c.shape() == fresh[j].shape() && c.fits_on(map, fresh[j])
    })
    let mut found = if there is [j] { j } else { -1 }
    if found < 0 && c is Circle(centre, _) {
      let old = []
      for i, x in cur {
        if x is Circle(p, r) && p == centre {
          old.push({ id: i, r, held: false, })
        }
      }
      let new = there.filter_map(j => {
        if fresh[j] is Circle(_, r) {
          Some({ id: j, r, held: false, })
        } else {
          None
        }
      })
      if old.length() == new.length() &&
        pair_by_radius(old, new) is Some(pairs) &&
        pairs.length() == old.length() {
        for pair in pairs {
          if pair.0 == k {
            found = pair.1
          }
        }
      }
    }
    if found < 0 || used[found] {
      return None
    }
    used[found] = true
    out.push(found)
  }
  Some(out)
}
