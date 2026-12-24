// Taking curves and points out of a sketch, with everything that referred to
// them. Ported from `remove_curves`, `remove_points` and what they call in
// `crates/sketch/src/model.rs`.

///|
/// A point held on a curve within this of one of its ends is at that end (mm).
const END_TOL : Double = 1.0e-5

///|
/// The same curve over the points `f` gives for its own.
pub fn CurveKind::map_points(
  self : CurveKind,
  f : (Int32) -> Int32,
) -> CurveKind {
  match self {
    Line(a~, b~) => Line(a=f(a), b=f(b))
    Circle(c~, r~) => Circle(c=f(c), r~)
    Arc(c~, a~, b~) => Arc(c=f(c), a=f(a), b=f(b))
    Ellipse(c~, m~, r~) => Ellipse(c=f(c), m=f(m), r~)
    Spline(pts~, control~, degree~, periodic~, nurbs~, handles~) =>
      Spline(
        pts=pts.map(f),
        control~,
        degree~,
        periodic~,
        nurbs~,
        handles=handles.map(f),
      )
    Conic(a~, b~, apex~, rho~) => Conic(a=f(a), b=f(b), apex=f(apex), rho~)
  }
}

///|
priv suberror Gone

///|
/// The constraint with its points and curves renumbered; `None` when one of
/// them has no new number.
pub fn ConstraintKind::remap(
  self : ConstraintKind,
  pmap : (Int32) -> Int32?,
  cmap : (Int32) -> Int32?,
) -> ConstraintKind? {
  fn fp(i : Int32) -> Int32 raise Gone {
    match pmap(i) {
      Some(n) => n
      None => raise Gone
    }
  }

  fn fc(i : Int32) -> Int32 raise Gone {
    match cmap(i) {
      Some(n) => n
      None => raise Gone
    }
  }

  let out : ConstraintKind = try {
    match self {
      PatternPoint(p~, q~, center~, angle~, offset~, directions~) =>
        PatternPoint(
          p=fp(p),
          q=fp(q),
          center=match center {
            Some(c) => Some(fp(c))
            None => None
          },
          angle~,
          offset~,
          directions=directions.map(d => {
            match d {
              Some((l, along)) => Some((fc(l), along))
              None => None
            }
          }),
        )
      PatternRadius(a~, b~) => PatternRadius(a=fc(a), b=fc(b))
      Coincident(p~, q~) => Coincident(p=fp(p), q=fp(q))
      PointOnCurve(p~, c~) => PointOnCurve(p=fp(p), c=fc(c))
      PointAlong(p~, c~, at~) => PointAlong(p=fp(p), c=fc(c), at~)
      Horizontal(l~) => Horizontal(l=fc(l))
      Vertical(l~) => Vertical(l=fc(l))
      HorizontalPoints(p~, q~) => HorizontalPoints(p=fp(p), q=fp(q))
      VerticalPoints(p~, q~) => VerticalPoints(p=fp(p), q=fp(q))
      Parallel(a~, b~) => Parallel(a=fc(a), b=fc(b))
      Perpendicular(a~, b~) => Perpendicular(a=fc(a), b=fc(b))
      Collinear(a~, b~) => Collinear(a=fc(a), b=fc(b))
      Tangent(a~, b~) => Tangent(a=fc(a), b=fc(b))
      Smooth(a~, b~) => Smooth(a=fc(a), b=fc(b))
      Equal(a~, b~) => Equal(a=fc(a), b=fc(b))
      Concentric(a~, b~) => Concentric(a=fc(a), b=fc(b))
      Midpoint(p~, l~) => Midpoint(p=fp(p), l=fc(l))
      Symmetric(p~, q~, l~) => Symmetric(p=fp(p), q=fp(q), l=fc(l))
      SymmetricLines(a~, b~, l~) => SymmetricLines(a=fc(a), b=fc(b), l=fc(l))
      Fix(p~) => Fix(p=fp(p))
      // The pierced curve is another sketch's, named by id.
      Pierce(p~, sketch~, curve~, plane~, world~) =>
        Pierce(p=fp(p), sketch~, curve~, plane~, world~)
      Distance(p~, q~, value~) => Distance(p=fp(p), q=fp(q), value~)
      DistanceX(p~, q~, value~) => DistanceX(p=fp(p), q=fp(q), value~)
      DistanceY(p~, q~, value~) => DistanceY(p=fp(p), q=fp(q), value~)
      PointLineDistance(p~, l~, value~) =>
        PointLineDistance(p=fp(p), l=fc(l), value~)
      LineCircleDistance(l~, c~, value~, inside~, far~) =>
        LineCircleDistance(l=fc(l), c=fc(c), value~, inside~, far~)
      PointCircleDistance(p~, c~, value~, inside~, far~, axis~) =>
        PointCircleDistance(p=fp(p), c=fc(c), value~, inside~, far~, axis~)
      CircleCircleDistance(a~, b~, value~, circles~, axis~) =>
        CircleCircleDistance(a=fc(a), b=fc(b), value~, circles~, axis~)
      Length(l~, value~) => Length(l=fc(l), value~)
      LineAngle(l~, value~) => LineAngle(l=fc(l), value~)
      ArcSweep(c~, value~) => ArcSweep(c=fc(c), value~)
      SlotOverallLength(a~, b~, value~) =>
        SlotOverallLength(a=fc(a), b=fc(b), value~)
      Radius(c~, value~) => Radius(c=fc(c), value~)
      Diameter(c~, value~) => Diameter(c=fc(c), value~)
      Angle(a~, b~, value~, flip~) => Angle(a=fc(a), b=fc(b), value~, flip~)
      ArcLength(c~, value~) => ArcLength(c=fc(c), value~)
      LinearDiameter(p~, l~, value~) => LinearDiameter(p=fp(p), l=fc(l), value~)
      PatternSpacing(..) | OffsetDistance(..) => self
    }
  } catch {
    _ => return None
  }
  Some(out)
}

///|
/// The new numbers of `n` things once `gone` are taken out; -1 for those.
fn renumber(n : Int32, gone : (Int32) -> Bool) -> Array[Int32] {
  let mut next = 0
  Array::makei(n, i => {
    if gone(i) {
      -1
    } else {
      next += 1
      next - 1
    }
  })
}

///|
/// `all` without the ones at the indices `gone`.
fn[T] without(all : Array[T], gone : Set[Int32]) -> Array[T] {
  let out = []
  for i, x in all {
    if !gone.contains(i) {
      out.push(x)
    }
  }
  out
}

///|
fn new_number(map : Array[Int32], i : Int32) -> Int32? {
  match map.get(i) {
    Some(n) if n >= 0 => Some(n)
    _ => None
  }
}

///|
/// Renumber every constraint, dropping the ones that lose a point or curve.
fn Sketch::remap_constraints(
  self : Sketch,
  pmap : (Int32) -> Int32?,
  cmap : (Int32) -> Int32?,
) -> Unit {
  self.constraints = self.constraints.filter(c => {
    match c.kind.remap(pmap, cmap) {
      Some(kind) => {
        c.kind = kind
        true
      }
      None => false
    }
  })
}

///|
/// The axis lines drawn with an ellipse, read from the constraints: the first
/// line the centre bisects through the end of the major axis, with that line's
/// other end, and the first other one with an end held on the ellipse, with that
/// end and the other. `None` when there is neither.
pub fn Sketch::ellipse_axis_lines(
  self : Sketch,
  e : Int32,
) -> ((Int32, Int32)?, (Int32, Int32, Int32)?)? {
  guard self.curves.get(e) is Some({ kind: Ellipse(c~, m~, ..), .. }) else {
    return None
  }
  let held = []
  let on = []
  for k in self.constraints {
    match k {
      { driven: false, kind: Midpoint(p~, l~), .. } if p == c => held.push(l)
      { driven: false, kind: PointOnCurve(p~, c~), .. } if c == e => on.push(p)
      _ => ()
    }
  }
  held.sort()
  held.dedup()
  let mut major = None
  for l in held {
    if self.curves.get(l) is Some({ kind: Line(a~, b~), .. }) &&
      (a == m || b == m) {
      major = Some((l, if a == m { b } else { a }))
      break
    }
  }
  let mut minor = None
  for l in held {
    guard self.curves.get(l) is Some({ kind: Line(a~, b~), .. }) else {
      continue
    }
    if major is Some((first, _)) && first == l {
      continue
    }
    if on.contains(a) {
      minor = Some((l, a, b))
      break
    } else if on.contains(b) {
      minor = Some((l, b, a))
      break
    }
  }
  if major is None && minor is None {
    None
  } else {
    Some((major, minor))
  }
}

///|
/// Remove curves, by index, and then the points of theirs that no curve uses any
/// more (never the origin, nor a removed ellipse's centre while one of its axes
/// stays), and the constraints on what went. Patterns and groups lose what went
/// too. A spline goes with its handle lines or its control polygon; one of those
/// alone takes the others with it and leaves the spline, without handles.
pub fn Sketch::remove_curves(self : Sketch, which : Array[Int32]) -> Unit {
  let which = which.copy()
  self.add_spline_guides(which)
  which.sort()
  which.dedup()
  let gone = Set(which)
  let mut owned = []
  for i, c in self.curves {
    if gone.contains(i) {
      owned.append(c.kind.point_ids())
    }
  }
  // The centre of an ellipse still bisects an axis that stays.
  let centres = []
  for e in which {
    if self.curves.get(e) is Some({ kind: Ellipse(c~, ..), .. }) &&
      self.ellipse_axis_lines(e) is Some((major, minor)) &&
      (
        (major is Some((l, _)) && !gone.contains(l)) ||
        (minor is Some((l, _, _)) && !gone.contains(l))
      ) {
      centres.push(c)
    }
  }
  owned = owned.filter(p => !centres.contains(p))
  let on_ends = self.points_on_ends_of(gone)
  self.drop_curves(which)
  for pair in on_ends {
    self.tie(pair.0, pair.1)
  }
  let used = self.points_in_use()
  let orphans = owned.filter(p => p != 0 && !used.contains(p))
  orphans.sort()
  orphans.dedup()
  self.keep_ties_through(orphans)
  self.remove_points(orphans)
  self.release_cut_pieces()
  self.prune_links()
  self.prune_patterns()
  self.prune_groups_and_axes()
}

///|
/// Make two points coincident; in a full sketch they come apart instead.
fn Sketch::tie(self : Sketch, p : Int32, q : Int32) -> Unit {
  try self.add_constraint(Coincident(p~, q~)) |> ignore catch {
    _ => ()
  }
}

///|
/// The points some curve uses.
fn Sketch::points_in_use(self : Sketch) -> Set[Int32] {
  let used = Set([])
  for c in self.curves {
    for p in c.kind.point_ids() {
      used.insert(p)
    }
  }
  used
}

///|
/// Points held on one of the curves `which` exactly at one of its ends, each with
/// that end: what else ends there met the curve through them. Pairs that are
/// coincident already are left out.
fn Sketch::points_on_ends_of(
  self : Sketch,
  which : Set[Int32],
) -> Array[(Int32, Int32)] {
  let n = self.points.length()
  let joined = Array::makei(n, i => i)
  for c in self.constraints {
    if c.kind is Coincident(p~, q~) && p < n && q < n {
      @union_find.union(joined, p, q)
    }
  }
  let pairs = []
  for k in self.constraints {
    guard k.kind is PointOnCurve(p~, c~) && which.contains(c) else { continue }
    guard self.curves.get(c) is Some(curve) &&
      curve.kind.ends() is Some((a, b)) &&
      self.point(p) is Some(at) else {
      continue
    }
    for end in [a, b] {
      guard self.point(end) is Some(e) else { continue }
      if end != p &&
        at.dist(e) <= END_TOL &&
        @union_find.find(joined, p) != @union_find.find(joined, end) {
        @union_find.union(joined, p, end)
        pairs.push((p, end))
      }
    }
  }
  pairs
}

///|
/// Tie points that are coincident only through points about to go.
fn Sketch::keep_ties_through(self : Sketch, gone : Array[Int32]) -> Unit {
  if gone.is_empty() {
    return
  }
  let gone = Set(gone)
  let n = self.points.length()
  // What is one with every point, and with the points that stay only.
  let all = Array::makei(n, i => i)
  let kept = Array::makei(n, i => i)
  for c in self.constraints {
    if c.kind is Coincident(p~, q~) {
      @union_find.union(all, p, q)
      if !gone.contains(p) && !gone.contains(q) {
        @union_find.union(kept, p, q)
      }
    }
  }
  let first : Map[Int32, Int32] = Map([])
  let ties = []
  for x in 0..<n {
    if gone.contains(x) {
      continue
    }
    let root = @union_find.find(all, x)
    match first.get(root) {
      None => first[root] = x
      Some(f) =>
        if @union_find.find(kept, f) != @union_find.find(kept, x) {
          @union_find.union(kept, f, x)
          ties.push((f, x))
        }
    }
  }
  for t in ties {
    self.tie(t.0, t.1)
  }
}

///|
/// Whether a curve uses the point.
pub fn Sketch::point_used_by_curve(self : Sketch, p : Int32) -> Bool {
  self.curves.any(c => c.kind.uses(p))
}

///|
/// Remove curves only: their points stay. Constraints on them go.
fn Sketch::drop_curves(self : Sketch, which : Array[Int32]) -> Unit {
  self.prune_offsets_for_removed_curves(which)
  if which.is_empty() {
    return
  }
  self.prune_equations(which)
  let gone = Set(which)
  let cmap = renumber(self.curves.length(), i => gone.contains(i))
  self.curves = without(self.curves, gone)
  self.remap_constraints(p => Some(p), c => new_number(cmap, c))
}

///|
/// Remove points (never the origin) and every curve and constraint that uses
/// them.
pub fn Sketch::remove_points(self : Sketch, which : Array[Int32]) -> Unit {
  if which.is_empty() {
    return
  }
  let removed = Set(which.filter(p => p != 0))
  let dead = []
  for i, c in self.curves {
    if c.kind.point_ids().any(p => removed.contains(p)) {
      dead.push(i)
    }
  }
  self.add_guides_of(dead, self.splines_among(dead))
  // Points that only a removed curve owned go too when nothing else uses them.
  let private = []
  for i in dead {
    match self.curves.get(i) {
      Some(c) if self.is_freeform_offset_output(c.id) =>
        private.append(c.kind.point_ids())
      Some({ kind: Spline(handles~, ..), .. }) => private.append(handles)
      _ => ()
    }
  }
  self.drop_curves(dead)
  if !private.is_empty() {
    let used = self.points_in_use()
    for k in self.constraints {
      for p in k.kind.indices().0 {
        used.insert(p)
      }
    }
    for p in private {
      if p != 0 && !used.contains(p) {
        removed.insert(p)
      }
    }
  }
  let pmap = renumber(self.points.length(), i => removed.contains(i))
  for c in self.curves {
    c.kind = c.kind.map_points(p => new_number(pmap, p).unwrap_or(0))
  }
  self.remap_constraints(p => new_number(pmap, p), c => Some(c))
  self.points = without(self.points, removed)
  self.prune_links()
  self.prune_patterns()
  self.prune_groups_and_axes()
}

///|
/// The ids of the splines among the curves `which`.
fn Sketch::splines_among(self : Sketch, which : Array[Int32]) -> Set[String] {
  let out = Set([])
  for i in which {
    if self.curves.get(i) is Some({ kind: Spline(..), id, .. }) {
      out.insert(id)
    }
  }
  out
}

///|
/// Add to `which` the handle lines and polygon sides of the splines `owners`.
fn Sketch::add_guides_of(
  self : Sketch,
  which : Array[Int32],
  owners : Set[String],
) -> Unit {
  if owners.is_empty() {
    return
  }
  let there = Set(which)
  for i, c in self.curves {
    if c.spline_guide_owner() is Some(owner) &&
      owners.contains(owner) &&
      !there.contains(i) {
      which.push(i)
    }
  }
}

///|
/// Add to the curves about to go the guide lines that go with them. A spline that
/// loses a handle line loses all its handles.
fn Sketch::add_spline_guides(self : Sketch, which : Array[Int32]) -> Unit {
  self.add_guides_of(which, self.splines_among(which))
  let bare = Set([])
  for i in which {
    if self.curves.get(i) is Some(c) && c.spline_guide_owner() is Some(owner) {
      bare.insert(owner)
    }
  }
  if bare.is_empty() {
    return
  }
  for c in self.curves {
    if bare.contains(c.id) {
      c.drop_handles()
    }
  }
  self.add_guides_of(which, bare)
}
