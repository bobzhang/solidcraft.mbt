// `crates/sketch/src/profiles.rs`: the profiles of a sketch, and picking one of them.

///|
/// A closed region usable by features, with the ids of the curves bounding it.
pub struct Profile {
  region : @values.Region2
  /// Curve ids of the outer loop.
  outer_curves : Array[String]
  /// For each piece of `outer_curves`, the other curves lying on it: a side drawn on a
  /// projected edge is named after the earlier curve, and a pick by the drawn curves still
  /// finds the profile (`profile_by_curves`, #20503).
  priv outer_alternates : Array[Array[String]]
  /// Curve ids of each hole loop.
  hole_curves : Array[Array[String]]
  area : Double
  centroid : @values.Vec2
  priv complete_outer : Array[String]?
  priv complete_holes : Array[Array[String]]?
  // `Profile::contains`'s outer box and sampled loops, made on first use from `region`:
  // hovering asks every profile on each mouse move.
  priv mut hull : HullBox?
  priv mut outline : RegionOutline?
}

///|
/// A box around a loop, or `None` where none is sure.
priv struct HullBox(@geom.Aabb2?)

///|
/// Whole source boundaries, certified by complete graph-piece coverage. Crossings that
/// subdivide the boundary, missing spans and unknown sampled geometry cannot acquire it.
pub fn Profile::whole_curve_boundaries(
  self : Profile,
) -> (Array[String], Array[Array[String]])? {
  if (self.complete_outer, self.complete_holes) is (Some(outer), Some(holes)) {
    Some((outer.copy(), holes.map(h => h.copy())))
  } else {
    None
  }
}

///|
/// The whole source curves of the outer loop alone, certified as in
/// `Profile::whole_curve_boundaries`, whether or not the holes are whole.
pub fn Profile::whole_outer_curves(self : Profile) -> Array[String]? {
  self.complete_outer.map(ids => ids.copy())
}

///|
/// Whether `p` is in the profile: what `region.contains(p)` answers, from the loops sampled
/// once. A point clearly outside the outer loop's box (`hull_box`) is answered without
/// sampling anything, so the profiles away from the cursor cost a box test.
pub fn Profile::contains(self : Profile, p : @values.Vec2) -> Bool {
  let hull = match self.hull {
    Some(HullBox(b)) => b
    None => {
      let b = hull_box(self.region.outer)
      self.hull = Some(HullBox(b))
      b
    }
  }
  if hull is Some(b) && clearly_excludes(b, p) {
    return false
  }
  let outline = match self.outline {
    Some(o) => o
    None => {
      let o = RegionOutline::new(self.region)
      self.outline = Some(o)
      o
    }
  }
  outline.contains(p)
}

///|
/// All curve ids bounding the profile.
pub fn Profile::curve_ids(self : Profile) -> Array[String] {
  let v = self.outer_curves.copy()
  for h in self.hole_curves {
    v.append(h)
  }
  v
}

///|
/// The profiles of a sketch, and whether some were possibly left out.
pub struct ProfileSearch {
  profiles : Array[Profile]
  /// A group of touching curves was too large to search completely (more than
  /// `MAX_PROFILE_EDGES` pieces), so some of its profiles may be missing or not split where
  /// curves cross. The caller should say so rather than drop profiles silently.
  incomplete : Bool
}

///|
/// Find all closed profiles of a sketch. Curves are split where other curves end on them or
/// cross them, like a drawing would be read.
pub fn find_profiles(sk : @sketch.Sketch) -> Array[Profile] {
  find_profiles_checked(sk).profiles
}

///|
/// `find_profiles`, also telling whether the search was cut short.
///
/// The search runs island by island: curves whose (slightly enlarged) bounds do not touch any
/// curve of another group cannot cut, join or overlap it, so each group's loops are found on
/// their own. The loops are nested into profiles over the whole sketch afterwards, so a contour
/// inside another one without touching it still becomes its hole, and the profiles, their order
/// and their curve ids are the ones a single search over the whole sketch finds.
pub fn find_profiles_checked(sk : @sketch.Sketch) -> ProfileSearch {
  let d = Drawing::of(sk)
  search(d, searched_curves(sk, d), MAX_PROFILE_EDGES, true)
}

///|
/// The profiles that `curves` of `d` make, with at most `max_edges` pieces to an island;
/// island by island if `split`.
fn search(
  d : Drawing,
  curves : Array[Int32],
  max_edges : Int32,
  split : Bool,
) -> ProfileSearch {
  let groups = if split { islands(d, curves) } else { [curves] }
  let found = groups.map(group => island_loops(d, group, max_edges))
  { profiles: assemble(d, found), incomplete: found.any(i => i.incomplete), }
}

///|
/// Why no single profile is bounded by a list of curves.
#derive(Eq, Debug)
pub(all) suberror CurvePick {
  /// No profile's outer loop is made of exactly those curves.
  Missing
  /// This many profiles are (e.g. both halves of a circle cut by a line).
  Ambiguous(Int32)
}

///|
/// The profile picked by the curves around it, by index into `profiles`. A profile matches when
/// its outer loop is made of the listed curves and no others: every listed curve, or a piece of
/// it where other curves cut it, lies on the loop, and every piece of the loop belongs to a
/// listed curve. Order and repeats don't matter. Holes don't take part (islands inside a profile
/// are its holes, as for a profile picked by a point). When several profiles match, one whose
/// loop has exactly the listed pieces (a curve listed twice for two pieces) wins; otherwise the
/// pick is ambiguous, never a guess. When no loop is made of exactly the listed curves, a piece
/// another curve lies on (a side drawn on a projected edge, #20503) may stand for that curve.
pub fn profile_by_curves(
  profiles : Array[Profile],
  ids : Array[String],
) -> Int32 raise CurvePick {
  let want = @hashset.HashSet(ids)
  if want.is_empty() {
    raise Missing
  }
  let hits = []
  for i, p in profiles {
    if !p.outer_curves.is_empty() &&
      p.outer_curves.all(id => want.contains(id)) &&
      @hashset.HashSet(p.outer_curves).length() == want.length() {
      hits.push(i)
    }
  }
  if hits.is_empty() {
    // Every piece is a listed curve or lies on one, and every listed curve names a piece.
    for i, p in profiles {
      let named : @hashset.HashSet[String] = @hashset.HashSet([])
      let mut covers = true
      for k, id in p.outer_curves {
        let mut on = false
        if want.contains(id) {
          named.insert(id)
          on = true
        }
        for other in p.outer_alternates.get(k).unwrap_or([]) {
          if want.contains(other) {
            named.insert(other)
            on = true
          }
        }
        if !on {
          covers = false
          break
        }
      }
      if covers && named.length() == want.length() {
        hits.push(i)
      }
    }
  }
  match hits {
    [] => raise Missing
    [i] => i
    _ => {
      let sorted = (v : Array[String]) => {
        let v = v.copy()
        v.sort()
        v
      }
      let exact = sorted(ids)
      match hits.filter(i => sorted(profiles[i].outer_curves) == exact) {
        [i] => i
        _ => raise Ambiguous(hits.length())
      }
    }
  }
}

///|
/// Whether `p` lies clearly outside `b`: past every side by a margin that covers rounding, so no
/// closed polyline with its corners in the box contains `p` by the even-odd rule
/// (`Ring::contains`). False when unsure (an empty box, values too large for the margin); true
/// for a point that is not a number, which no polyline contains either.
fn clearly_excludes(b : @geom.Aabb2, p : @values.Vec2) -> Bool {
  let big = b.min.x
    .abs()
    .fmax(b.min.y.abs())
    .fmax(b.max.x.abs())
    .fmax(b.max.y.abs())
  if b.is_empty() || !(big < 1.0e150) {
    return false
  }
  let m = 1.0e-9 * (1.0 + big)
  !(p.x >= b.min.x - m &&
  p.x <= b.max.x + m &&
  p.y >= b.min.y - m &&
  p.y <= b.max.y + m)
}

///|
/// A box holding the whole loop and every polyline of it (`Loop2Geom::polyline`), from its end
/// and control points (an arc's whole circle), without sampling: each curve kind stays inside
/// its control points. `None` when that is not sure: a conic with a negative weight leaves its
/// control triangle, or a value is not finite.
fn hull_box(l : @values.Loop2) -> @geom.Aabb2? {
  let points = []
  for s in l.segs {
    match s {
      Line(a~, b~) => points.append([a, b])
      Arc(center~, radius~, ..) => {
        let r = @values.vec2(radius.abs(), radius.abs())
        points.append([center - r, center + r])
      }
      Cubic(p0~, p1~, p2~, p3~) => points.append([p0, p1, p2, p3])
      Conic(a~, apex~, b~, w~) => {
        if !(is_finite(w) && w >= 0.0) {
          return None
        }
        points.append([a, apex, b])
      }
      Bezier(p) => points.append(p)
    }
  }
  if points.is_empty() || points.any(p => !p.is_finite()) {
    None
  } else {
    Some(hull(points))
  }
}

///|
/// A region's loops as the polylines `Region2Geom::contains` tests a point against, each with
/// its box. Hovering a sketch asks every profile under the cursor on each mouse move; sampled
/// once, the curves are not sampled again, and a loop whose box is clearly away from the point
/// is passed over by the box alone. The answers are those of `contains` on the region it was
/// made from.
priv struct RegionOutline {
  /// The outer loop, then the holes; a box only when every corner is finite.
  loops : Array[(@geom.Ring[@values.Vec2], @geom.Aabb2?)]
}

///|
fn RegionOutline::new(r : @values.Region2) -> RegionOutline {
  let loops = r
    .loops()
    .map(l => {
      let ring = l.polyline(CONTAINS_TOL)
      let bounds = if ring.items.all(p => p.is_finite()) {
        Some(hull(ring.items))
      } else {
        None
      }
      (ring, bounds)
    })
  { loops, }
}

///|
fn RegionOutline::contains(self : RegionOutline, p : @values.Vec2) -> Bool {
  for k, l in self.loops {
    let (ring, bounds) = l
    let inside = !(bounds is Some(b) && clearly_excludes(b, p)) &&
      ring.contains(p)
    if inside != (k == 0) {
      return false
    }
  }
  !self.loops.is_empty()
}

///|
/// The innermost profile containing a sketch point, by index into `profiles`.
pub fn profile_at_point(profiles : Array[Profile], p : @values.Vec2) -> Int32? {
  let mut best : Int32? = None
  for i, q in profiles {
    if q.contains(p) &&
      (match best {
        None => true
        Some(b) => total_cmp(q.area, profiles[b].area) < 0
      }) {
      best = Some(i)
    }
  }
  best
}

///|
/// The distinct curve ids of a loop, in loop order (a curve cut into pieces is listed once).
pub fn distinct_curves(ids : Array[String]) -> Array[String] {
  let seen : @hashset.HashSet[String] = @hashset.HashSet([])
  let out = []
  for id in ids {
    if !seen.contains(id) {
      seen.insert(id)
      out.push(id)
    }
  }
  out
}
