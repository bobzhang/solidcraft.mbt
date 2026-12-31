// New in this port, not ported: a body with one run of curved edges blended (`canal.mbt`): a
// closed run, all of one loop of the flat face, or an open one that ends at flat faces.

///|
/// How a run ends at a vertex.
priv struct CanalEnd {
  /// The vertices on the flat face and on the wall, and the edge from the first to the second.
  vertices : (Int32, Int32)
  across : Int32
  /// Where the blend's rails and the edge between them end, by the blend's own parameter: none
  /// where the end is square.
  slant : ((Double) -> Double raise DressError)?
  /// The face it ends on, and there the edge across where that isn't flat.
  face : Int32?
  on_face : @brep.Curve2?
  /// Where the blend ends on another of its run: its ends along the edges there.
  parts : Array[EndPart]
}

///|
/// Takes the edges that run on smoothly from curved ones out of `others`: they are blended with
/// them, along one flat face.
fn with_what_runs_on(
  draft : Draft,
  curved : Array[(Int32, Int32, Cut)],
  others : Array[(Int32, Int32, Cut)],
) -> Unit raise DressError {
  let mut i = 0
  while curved.get(i) is Some(c) {
    i += 1
    let ends = at(draft.edges, c.1).ends
    let rest = others.copy()
    others.clear()
    for o in rest {
      let to = at(draft.edges, o.1).ends
      let mut on = false
      for v in [ends.0, ends.1] {
        on = on ||
          (
            (to.0 == v || to.1 == v) &&
            to.0 != to.1 &&
            draft.turn_at(c.1, o.1, v) < CHAIN_ANGLE
          )
      }
      if on {
        curved.push(o)
      } else {
        others.push(o)
      }
    }
  }
}

///|
/// The runs of the edges `cuts` this file blends: edges of one flat face, one size and one
/// pick's kind that follow each other, each run from a curved one.
fn canal_runs(
  draft : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[Array[(Int32, Int32, Cut)]] raise DressError {
  let runs : Array[Array[(Int32, Int32, Cut)]] = []
  let left : Array[(Int32, Int32, Cut)] = []
  let curved : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    if draft.flat_beside(c.1) is None {
      left.push(c)
    } else {
      curved.push(c)
    }
  }
  left.append(curved)
  while left.pop() is Some(first) {
    let run = [first]
    guard draft.flat_beside(first.1) is Some(flat) else {
      raise NotCovered(BETWEEN_CURVED)
    }
    let mut i = 0
    while run.get(i) is Some(c) {
      let ends = at(draft.edges, c.1).ends
      let rest = left.copy()
      left.clear()
      for o in rest {
        let to = at(draft.edges, o.1).ends
        let meets = [to.0, to.1].iter().any(v => v == ends.0 || v == ends.1)
        let (a, b) = draft.edge_faces(o.1)
        if meets && (a == flat || b == flat) {
          run.push(o)
        } else {
          left.push(o)
        }
      }
      i += 1
    }
    runs.push(run)
  }
  runs
}

///|
/// The flat face beside an edge, none where both are.
fn Draft::flat_beside(self : Draft, edge : Int32) -> Int32? raise DressError {
  let (a, b) = self.edge_faces(edge)
  match (at(self.faces, a).surface, at(self.faces, b).surface) {
    (Plane(..), Plane(..)) => None
    (Plane(..), _) => Some(a)
    (_, Plane(..)) => Some(b)
    _ => None
  }
}

///|
/// The canals of a run, those of its straight edges by the walls beside them.
fn Draft::canals(
  self : Draft,
  run : Array[(Int32, Int32, Cut)],
  beside~ : Bool = false,
) -> Array[Canal] raise DressError {
  // straight lines of a curved wall by themselves have an exact blend, not made here
  // (a free wall may curve away from its straight edge)
  let free = (edge : Int32) => {
    let (a, b) = self.edge_faces(edge) catch { _ => return false }
    [a, b]
    .iter()
    .any(f => {
      self.faces.get(f)
      is Some({ surface: Spline(..) | RationalSpline(..), .. })
    })
  }
  guard run
    .iter()
    .any(c => {
      !(self.edges.get(c.1) is Some({ curve: Line(..), .. })) ||
      free(c.1) ||
      (self.flat_beside(c.1) catch { _ => None }) is None
    }) else {
    raise NotCovered("an edge along its wall's lines")
  }
  let made : Array[Canal?] = []
  let mut flat : Int32? = None
  for c in run {
    if self.flat_beside(c.1) is None {
      made.push(None)
    } else {
      let canal = self.canal(c.1, c.2)
      flat = Some(canal.flat)
      made.push(Some(canal))
    }
  }
  // all of them straight: a face they share
  if flat is None && run.get(0) is Some(first) {
    let (a, b) = self.edge_faces(first.1)
    for f in [b, a] {
      let mut all = true
      for c in run {
        let (g, h) = self.edge_faces(c.1)
        all = all && (g == f || h == f)
      }
      if all {
        flat = Some(f)
      }
    }
  }
  guard flat is Some(flat) else { raise NotCovered(BETWEEN_CURVED) }
  let out : Array[Canal] = []
  for k, c in run {
    if at(made, k) is Some(canal) {
      guard canal.flat == flat else { raise NotCovered(BETWEEN_CURVED) }
      out.push(canal)
      continue
    }
    let ends = at(self.edges, c.1).ends
    let line = (v : Int32) => {
      let mut found : @values.Vec3? = None
      for j, o in made {
        guard o is Some(o) && j != k else { continue }
        let (a, b) = at(self.edges, o.edge).ends
        if a == v || b == v {
          if self.turn_at(c.1, o.edge, v) < CHAIN_ANGLE {
            found = Some(o.line_across(b == v))
          }
        }
      }
      found
    }
    out.push(self.straight_canal(c.1, c.2, flat, (line(ends.0), line(ends.1))))
  }
  self.held_offsets(out, beside)
}

///|
/// The chamfers of a chain with what they keep along it (`chain_wedge` and
/// `prepare_chamfers_along` of solidcore-blend's two_offsets.rs): where its edges between flat
/// faces ask for the same two offsets the whole chain keeps those, where they don't each edge
/// keeps its setbacks. A closed chain without such an edge keeps its setbacks too.
fn Draft::held_offsets(
  self : Draft,
  canals : Array[Canal],
  beside : Bool,
) -> Array[Canal] raise DressError {
  if at(canals, 0).cut is Round(_) {
    return canals
  }
  let on_free = (c : Canal) => {
    self.faces.get(c.wall)
    is Some({ surface: Spline(..) | RationalSpline(..), .. })
  }
  // a ball or a torus: beside it the setback is measured on its curve (`offsets_on_curves`)
  let on_ball = (c : Canal) => !c.ruled && !on_free(c)
  let free = canals.iter().any(c => !c.ruled)
  if !free && canals.length() < 2 && !beside {
    return canals
  }
  // a chain goes on where the edges do, within 10 degrees
  let chain = canals.mapi((i, _) => i)
  for i, c in canals {
    let ends = at(self.edges, c.edge).ends
    for j in 0..<i {
      let d = at(canals, j)
      let its = at(self.edges, d.edge).ends
      for v in [ends.0, ends.1] {
        guard v == its.0 || v == its.1 else { continue }
        if self.turn_at(c.edge, d.edge, v) < PI / 18.0 {
          let (a, b) = (at(chain, i), at(chain, j))
          for k in 0..<chain.length() {
            if at(chain, k) == a {
              chain[k] = b
            }
          }
        }
      }
    }
  }
  let alone = !beside && chain.iter().all(k => k == at(chain, 0))
  if free {
    // (all of a run share its flat face)
    let out = canals.copy()
    for k in 0..<canals.length() {
      let own = Array::makei(chain.length(), i => i).filter(i => chain[i] == k)
      if own.is_empty() {
        continue
      }
      let mine = own.map(i => at(canals, i))
      let crossed = mine.map(c => self.beside_a_crossed_torus(c))
      // (which of two distances is on which face isn't known there, nor on a ball: where the faces
      // lean alike the original goes by the way its edge runs, which these bodies don't show)
      guard !mine
        .iter()
        .any(c => {
          c.cut is Flat(a, b) &&
          a != b &&
          (
            at(self.faces, c.wall).surface is Sphere(..) ||
            crossed.contains(true)
          )
        }) else {
        raise NotCovered("a chamfer beside a wall curved both ways")
      }
      let made = if mine.iter().any(on_ball) && !crossed.contains(true) {
        self.offsets_on_curves(mine)
      } else {
        self.one_offset(mine, !alone)
      }
      for n, i in own {
        out[i] = at(made, n)
      }
    }
    return out
  }
  let out = canals.copy()
  let kept : Array[(Double, Double)] = []
  for k in 0..<canals.length() {
    let own : Array[Int32] = []
    for i, c in chain {
      if c == k {
        own.push(i)
      }
    }
    if own.is_empty() {
      continue
    }
    let mine = own.map(i => at(canals, i))
    let made = self.held_along(mine, alone) catch {
      // a wall lofted between straight edges leans ever more along them
      NotCovered(_) as e => {
        guard mine
          .iter()
          .all(c => {
            at(self.faces, c.wall).surface is (Spline(..) | RationalSpline(..))
          }) else {
          raise e
        }
        self.one_offset(mine, !alone)
      }
      e => raise e
    }
    for n, i in own {
      let c = at(made, n)
      let mut held = c.held
      // two chains alike but for the rounding of their middles have the same offsets
      if c.held is Some((a, b)) {
        for o in kept {
          if (o.0 - a).abs() < 1.0e-7 && (o.1 - b).abs() < 1.0e-7 {
            held = Some(o)
            break
          }
        }
      }
      if held is Some(o) {
        kept.push(o)
      }
      out[i] = { ..c, held, found: Map([]), }
    }
  }
  out
}

///|
/// Whether the wall of `c` is the outer part of a torus that passes through itself: its ring smaller
/// than its tube, the edge on the ring's side of the axis. SolidCraft measures a chamfer there on the
/// straight section, as beside a surface of no simple kind (its app: 272.1173 mm³ off a profile
/// turned round, which is that section's amount, where the distances along the curve take 155.4595).
fn Draft::beside_a_crossed_torus(
  self : Draft,
  c : Canal,
) -> Bool raise DressError {
  guard at(self.faces, c.wall).surface
    is Torus(frame~, major_radius~, minor_radius~, ..) else {
    return false
  }
  let ring = major_radius.abs()
  guard ring < minor_radius else { return false }
  let z = unit_of(frame.x_axis.cross(frame.y_axis))
  let (e, _, _, _) = c.wall_at(c.start, (c.guess)(0.0))
  let h = (e - frame.origin).dot(z)
  let far = (e - frame.origin - z.scale(h)).len()
  let near = ((far - ring) * (far - ring) + h * h).sqrt() - minor_radius
  let across = ((far + ring) * (far + ring) + h * h).sqrt() - minor_radius
  near.abs() <= across.abs()
}

///|
/// The chamfers of a chain round balls and tori whose axis is the flat face's: the setbacks lie
/// straight from the edge to the feet on the faces' curves, and the two offsets that gives are the
/// same all along (`exact_section`). The whole chain takes them, or none of it does
/// (`chain_takes_curved`); what it does then isn't followed.
fn Draft::offsets_on_curves(
  self : Draft,
  canals : Array[Canal],
) -> Array[Canal] raise DressError {
  let unlike = NotCovered("a chamfer beside a wall curved both ways")
  let most = 0.5 * self.tolerance
  let mut first : (Double, Double)? = None
  for c in canals {
    guard at(self.faces, c.wall).surface is (Sphere(..) | Torus(..)) &&
      same_cut(c.cut, at(canals, 0).cut) else {
      raise unlike
    }
    for k in 0..<=8 {
      let (r1, r2) = c.offsets_on_curve(k.to_double() / 8.0)
      match first {
        None => first = Some((r1, r2))
        Some((a, b)) =>
          if (a - r1).abs() > most || (b - r2).abs() > most {
            raise unlike
          }
      }
    }
  }
  canals.map(c => { ..c, held: first, found: Map([]), })
}

///|
/// The chamfers of a chain beside free walls, which keep the two offsets that their distances ask
/// for at one wedge, as far as the wedge is the same all along (`prepare_chamfers_along`): that of
/// an edge between flat faces if there is one, else the narrowest, of the edges' middles where the
/// chain is open and of all places where it closes (`chain_wedge`). Where the offsets would differ
/// by more than half the body's tolerance, a single edge and a closed chain without one between
/// flat faces keep their setbacks at every station instead, and an open chain its one pair. A
/// chain that shares a face with another blend of the step (`shares`) keeps its one pair too, but
/// for a closed one whose edges' narrowest wedges differ already.
fn Draft::one_offset(
  self : Draft,
  canals : Array[Canal],
  shares : Bool,
) -> Array[Canal] raise DressError {
  let unlike = NotCovered("a chamfer beside a wall curved both ways")
  let ends : Array[Int32] = []
  for c in canals {
    let (a, b) = at(self.edges, c.edge).ends
    ends.push(a)
    ends.push(b)
  }
  let closed = ends
    .iter()
    .all(v => ends.iter().filter(w => w == v).count() == 2)
  // how the outward normals lean on each other: the least where the wedge is narrowest
  let mut low = @double.infinity
  let mut high = -low
  let mut middle = low
  let mut widest = high
  let flat : Array[Double] = []
  for c in canals {
    let mut least = @double.infinity
    guard same_cut(c.cut, at(canals, 0).cut) else { raise unlike }
    for k in 0..<=32 {
      let q = c.lean_at(c.start + (c.end - c.start) * k.to_double() / 32.0)
      low = fmin(low, q)
      high = fmax(high, q)
      least = fmin(least, q)
      if k == 16 {
        middle = fmin(middle, q)
        if at(self.faces, c.wall).surface is Plane(..) {
          flat.push(q)
        }
      }
    }
    widest = fmax(widest, least)
  }
  let cut = at(canals, 0).cut
  let (a0, b0) = cut.offsets(low)
  let (a1, b1) = cut.offsets(high)
  let most = 0.5 * self.tolerance
  let alike = (a1 - a0).abs() <= most && (b1 - b0).abs() <= most
  // (what unequal setbacks do where they would fold isn't followed)
  guard alike || (cut is Flat(a, b) && a == b) else { raise unlike }
  let apart = closed && (cut.offsets(widest).0 - a0).abs() > most
  if !alike &&
    (apart || !shares) &&
    (canals.length() == 1 || (closed && flat.is_empty())) {
    return canals.map(c => { ..c, by_feet: true, found: Map([]), })
  }
  guard flat.iter().all(q => (q - at(flat, 0)).abs() < 1.0e-12) else {
    raise unlike
  }
  let own = cut.offsets(
    flat.get(0).unwrap_or(if closed { low } else { middle }),
  )
  canals.map(c => { ..c, held: Some(own), found: Map([]), })
}

///|
/// What the design is told where the original may take another road.
const SLANTED_CONE_NOTE : String = "this chamfer keeps its distance all along the slanted edge, and SolidCraft may make parts of it narrower or wider"

///|
/// The same on a wall curved both ways.
const FREE_WALL_NOTE : String = "this chamfer keeps its distance all along an edge whose faces open at a changing angle, and SolidCraft may make parts of it narrower or wider"

///|
/// Where the original may have a rim in more pieces than this port's record.
const FLUSH_NOTE : String = "if an earlier cut or join lies flush with this chamfered rim, SolidCraft may make the chamfer slightly differently"

///|
/// Whether one of the chamfers `cuts` goes all round a free wall whose wedge changes, with one pair
/// of offsets because another blend of the step has a face with it. The original keeps the corners
/// of a flush tool on such a rim (its app: a box that takes nothing off, its top in the rim's
/// plane), so that the rim has several edges and is solved at every station instead
/// (`shares_a_face_with_another`), up to 4e-4 of the volume away. The record here doesn't show it.
fn Draft::kept_beside_another(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  for c in cuts {
    let (a, b) = self.edge_faces(c.1)
    guard c.2 is Flat(_, _) &&
      at(self.edges, c.1).ends.0 == at(self.edges, c.1).ends.1 &&
      self.flat_beside(c.1) is Some(_) &&
      cuts
      .iter()
      .any(o => {
        guard o.1 != c.1 else { return false }
        let (f, g) = self.edge_faces(o.1) catch { _ => return true }
        f == a || f == b || g == a || g == b
      }) else {
      continue
    }
    // alone it would be solved at every station, with other offsets where the wedge is another
    let canals = self.canals([c]) catch { _ => [] }
    for k in canals {
      guard at(self.faces, k.wall).surface is (Spline(..) | RationalSpline(..)) else {
        continue
      }
      let mut low = @double.infinity
      let mut high = -low
      for i in 0..<=32 {
        let q = k.lean_at(k.start + (k.end - k.start) * i.to_double() / 32.0)
        low = fmin(low, q)
        high = fmax(high, q)
      }
      let (a, _) = c.2.offsets(low)
      let (b, _) = c.2.offsets(high)
      if (a - b).abs() > 0.5 * self.tolerance {
        return true
      }
    }
  }
  false
}

///|
/// Whether one of the chamfers `cuts` keeps its setbacks along a single open edge of a free wall,
/// apart from the others. The original tries that too and keeps one offset where its trace fails
/// (`held_or_one_offset`): on a loft that is its own mirror image its app makes one of two
/// mirrored edges so and the other not, and the one as `one_offset` with one pair does, to 1e-11.
fn Draft::held_on_a_free_wall(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  for c in cuts {
    let e = at(self.edges, c.1)
    let (a, b) = self.edge_faces(c.1)
    let mut alone = e.ends.0 != e.ends.1
    for o in cuts {
      guard o.1 != c.1 else { continue }
      let (f, g) = self.edge_faces(o.1)
      alone = alone && f != a && f != b && g != a && g != b
    }
    guard alone && self.flat_beside(c.1) is Some(_) else { continue }
    let canals = self.canals([c]) catch { _ => [] }
    if canals.iter().any(k => k.by_feet) {
      return true
    }
  }
  false
}

///|
/// Whether the chamfers `cuts` have an open chain that keeps its setbacks along the slanted cut
/// of a cone. The original tries that too, but where its trace fails it keeps one offset instead
/// (`held_or_one_offset` of solidcore-ops' blend.rs), up to 4e-4 of the body's volume away. Where
/// the faces meet at one angle all along the two are the same. In 22 designs asked of the
/// reference application the 9 whose edge is in two pieces, where the cut's curve closes on it,
/// differ and the 13 with one piece don't; that isn't derived, so all of them are told.
fn Draft::on_a_slanted_cone(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  let straight = []
  let curved = []
  for c in cuts {
    if is_rim(self, c.1) || is_ring(self, c.1) {
      continue
    }
    if is_canal(self, c.1) {
      curved.push(c)
    } else {
      straight.push(c)
    }
  }
  with_what_runs_on(self, curved, straight)
  for run in canal_runs(self, curved) {
    let ends : Array[Int32] = []
    for c in run {
      let (a, b) = at(self.edges, c.1).ends
      ends.push(a)
      ends.push(b)
    }
    if ends.iter().all(v => ends.iter().filter(w => w == v).count() == 2) {
      continue
    }
    let canals = self.canals(run) catch { _ => [] }
    if canals.iter().any(c => c.held is Some(_)) {
      continue
    }
    for c in run {
      let (a, b) = self.edge_faces(c.1)
      guard is_canal(self, c.1) &&
        (
          at(self.faces, a).surface is Cone(..) ||
          at(self.faces, b).surface is Cone(..)
        ) else {
        continue
      }
      let alike = self.leans_alike(c) catch { _ => false }
      if !alike {
        return true
      }
    }
  }
  false
}

///|
/// How the outward normals of the faces lean on each other all along a chain, if that is alike.
fn lean_at_all(canals : Array[Canal]) -> Double? raise DressError {
  let mut low = @double.infinity
  let mut high = -low
  for c in canals {
    for i in 0..<33 {
      let k = c.station(i.to_double() / 32.0)
      let (_, _, _, normal) = c.wall_at(k.along, k.across_e)
      let q = normal.dot(c.normal)
      low = fmin(low, q)
      high = fmax(high, q)
    }
  }
  if high - low < 1.0e-9 {
    Some(0.5 * (low + high))
  } else {
    None
  }
}

///|
/// Whether the two faces of a curved edge meet at one angle all along it.
fn Draft::leans_alike(
  self : Draft,
  cut : (Int32, Int32, Cut),
) -> Bool raise DressError {
  lean_at_all([self.canal(cut.1, cut.2)]) is Some(_)
}

///|
/// One chain's part of `held_offsets`; `alone`: no other chain shares its flat face. An open one
/// that isn't, and has no edge between flat faces, keeps the offsets of its edges' narrowest
/// middle (`chain_wedge`, and `shares_a_face_with_another` in `prepare_sized_offsets`).
fn Draft::held_along(
  self : Draft,
  canals : Array[Canal],
  alone : Bool,
) -> Array[Canal] raise DressError {
  let mut held : (Double, Double)? = None
  let mut apart = false
  for c in canals {
    guard at(self.faces, c.wall).surface is Plane(..) else { continue }
    let (_, out) = self.flat_face(c.wall)
    let own = c.cut.offsets(out.dot(c.normal))
    match held {
      None => held = Some(own)
      Some(first) =>
        apart = apart ||
          (first.0 - own.0).abs() > 0.5 * self.tolerance ||
          (first.1 - own.1).abs() > 0.5 * self.tolerance
    }
  }
  if held is None {
    // each end of a closed chain is another edge's too
    let ends : Array[Int32] = []
    for c in canals {
      let (a, b) = at(self.edges, c.edge).ends
      ends.push(a)
      ends.push(b)
    }
    let closed = ends
      .iter()
      .all(v => ends.iter().filter(w => w == v).count() == 2)
    // where the faces meet at one angle all along the chain every place gives the same offset
    if !closed && lean_at_all(canals) is Some(_) {
      return canals
    }
    guard closed == alone else {
      raise NotCovered(
        if closed {
          "a curved chamfer beside another of the same feature"
        } else {
          "a chamfer of several curved edges that isn't closed"
        },
      )
    }
    // an open chain beside another blend keeps one offset, that of its edges' narrowest middle
    let mut narrowest = @double.infinity
    for c in canals {
      guard !closed else { break }
      // (on a cone the original measures it near there, at a place not found yet)
      guard at(self.faces, c.wall).surface is Cylinder(..) else {
        raise NotCovered("a curved chamfer beside another of the same feature")
      }
      let q = c.middle_lean(at(self.edges, c.edge))
      if q < narrowest {
        narrowest = q
        held = Some(c.cut.offsets(q))
      }
    }
  }
  if apart || held is None {
    return canals
  }
  // (none of the sections found with other offsets)
  canals.map(c => { ..c, held, found: Map([]), })
}

///|
/// How the outward normals lean on each other in the middle of an open edge, a part of a conic,
/// by the conic's own angle: there it runs along the chord of its ends.
///
/// On cylinders this is where SolidCraft 0.70.0 measures it. On cones it isn't quite, and the
/// place isn't known (it is the middle of the edge's own parameter there, on an edge that the
/// cut's curve closes on: the original has joined its two pieces, this port's record hasn't); `held_offsets` refuses them. For whoever derives it, three single chamfers
/// of 2 mm that SolidCraft makes with one offset. The wall has the radius 20 + z tan T and is
/// there from -t to t degrees at z = 0 (its flat sides are tapered by T too); the flat face goes
/// through (0, 0, 30) and has the normal (-tan 4°, -tan 16°, 1). The offset is the one with which
/// an integral made apart from this package removes SolidCraft's volume; the angles are those of
/// the wall, in degrees, where the edge has that offset and where its conic has its middle:
///
///      t   T   offset       at        the conic's middle
///     75   3   1.76345013    1.6845    1.7156
///     90   3   1.76279415    1.7615    1.7156
///     90  -5   2.06162200   -2.8194   -2.8918
///
/// The middle by the wall's angle (1.0005, 0.7955, -1.6658) and that by the parameter of an arc
/// in quarters (1.5078, 1.6701, -3.1039) are farther off.
fn Canal::middle_lean(self : Canal, e : DEdge) -> Double raise DressError {
  let (t0, t1) = e.interval
  let curve = e.nurbs.unwrap_or(e.curve)
  let chord = curve_at(curve, t1).0 - curve_at(curve, t0).0
  let aside = self.normal.cross(chord)
  let away = (t : Double) => curve_at(curve, t).1.dot(aside)
  let mut lo = t0
  let mut hi = t1
  let first = away(lo)
  guard aside.len() > 1.0e-9 && first * away(hi) < 0.0 else {
    raise NotCovered("a curved chamfer beside another of the same feature")
  }
  for _ in 0..<60 {
    let mid = 0.5 * (lo + hi)
    if away(mid) * first > 0.0 {
      lo = mid
    } else {
      hi = mid
    }
  }
  let (p, _) = curve_at(curve, 0.5 * (lo + hi))
  let off = (s : Double) => (self.station(s).e - p).len()
  let n = 64
  let mut best = 0
  let mut far = @double.infinity
  for i in 0..<=n {
    let d = off(i.to_double() / n.to_double())
    if d < far {
      far = d
      best = i
    }
  }
  let mut lo = fmax((best - 1).to_double() / n.to_double(), 0.0)
  let mut hi = fmin((best + 1).to_double() / n.to_double(), 1.0)
  for _ in 0..<100 {
    let third = (hi - lo) / 3.0
    if off(lo + third) < off(hi - third) {
      hi -= third
    } else {
      lo += third
    }
  }
  let k = self.station(0.5 * (lo + hi))
  guard (k.e - p).len() < 1.0e-6 else { raise Broken("an edge off its faces") }
  let (_, _, _, normal) = self.wall_at(k.along, k.across_e)
  normal.dot(self.normal)
}

///|
/// An edge cut back to the vertex `to`, or on to it, at its end `old`.
fn Draft::cut_back(
  self : Draft,
  edge : Int32,
  old : Int32,
  to : Int32,
) -> Unit raise DressError {
  let e = at(self.edges, edge)
  let place = at(self.vertices, to).point
  // (a straight edge goes on past its end, where the blend covers a corner of its face)
  let (t, whole) = match (e.nurbs, e.on_line(place)) {
    (None, Some(t)) => (t, e.curve)
    _ => e.parameter_of(place)
  }
  let (t0, t1) = e.interval
  let (interval, ends) = if e.ends.0 == old {
    ((t, t1), (to, e.ends.1))
  } else {
    ((t0, t), (e.ends.0, to))
  }
  guard interval.1 - interval.0 > 1.0e-9 else { raise too_large() }
  self.edges[edge] = if e.curve is Line(..) && e.nurbs is None {
    { ..e, interval, ends, }
  } else if e.nurbs is None {
    { ..e, curve: clipped(whole, interval.0, interval.1), interval, ends, }
  } else {
    {
      ..e,
      nurbs: Some(clipped(whole, interval.0, interval.1)),
      interval,
      ends,
    }
  }
}

///|
/// The parameter of a place on a line, or on the line past the edge's ends.
fn DEdge::on_line(self : DEdge, p : @values.Vec3) -> Double? raise DressError {
  guard self.curve is Line(..) else { return None }
  let (a, d) = curve_at(self.curve, 0.0)
  let l = d.dot(d)
  guard l > 0.0 else { return None }
  let t = (p - a).dot(d) / l
  if (a + d.scale(t) - p).len() < 1.0e-6 {
    Some(t)
  } else {
    None
  }
}

///|
/// Whether two blends of one run are of one size, each by its flat face and its wall.
fn same_cut(a : Cut, b : Cut) -> Bool {
  match (a, b) {
    (Round(r), Round(s)) => r == s
    (Flat(a, b), Flat(c, d)) => {
      // (a second size worked out from an angle, once for each arc of one rim)
      let one = (x : Double, y : Double) => (x - y).abs() <= 1.0e-12 * x
      one(a, c) && one(b, d)
    }
    _ => false
  }
}

///|
/// The body with one run blended; where a wall's seam is in the way, on that wall with its seam
/// elsewhere.
fn blend_canals(
  body : @brep.Brep,
  run : Array[(Int32, Int32, Cut)],
  beside~ : Bool = false,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  if draft.cut_by_seam(run) {
    return blend_unseamed(draft, before, run, beside~) catch {
      _ => blend_canals_on(Draft::hollow(body), before, run, beside~)
    }
  }
  blend_canals_on(draft, before, run, beside~) catch {
    // (a chamfer in two pieces has other offsets on each than the one along both)
    NotCovered(_) as first if run.length() == 1 || first_cut(run) is Round(_) =>
      // (what failed left its draft half changed)
      blend_unseamed(Draft::hollow(body), before, run, beside~) catch {
        _ => raise first
      }
    e => raise e
  }
}

///|
fn first_cut(run : Array[(Int32, Int32, Cut)]) -> Cut raise DressError {
  at(run, 0).2
}

///|
/// Whether two edges of an open run are one that a wall's seam cuts in two, and the smaller
/// piece of the wall lies no farther from its edge than the blend's size: there the original
/// has one blend along both, elsewhere one on either side.
fn Draft::cut_by_seam(
  self : Draft,
  run : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  let wall_of = (edge : Int32) => {
    let (a, b) = self.edge_faces(edge)
    if at(self.faces, a).surface is Plane(..) {
      (b, a)
    } else {
      (a, b)
    }
  }
  for c in run {
    let (wall, flat) = wall_of(c.1)
    guard at(self.faces, wall).surface is Cylinder(frame~, radius~) else {
      continue
    }
    let axis = frame.x_axis.cross(frame.y_axis)
    let (p, q) = at(self.edges, c.1).ends
    let joined = run
      .iter()
      .any(o => {
        o.1 != c.1 &&
        ({
          let (other, base) = wall_of(o.1)
          let (r, s) = at(self.edges, o.1).ends
          base == flat &&
          other != wall &&
          (p == r || p == s || q == r || q == s) &&
          at(self.faces, other).surface is Cylinder(frame=f, radius=r) &&
          (r - radius).abs() < 1.0e-9 * radius &&
          axis.cross(f.x_axis.cross(f.y_axis)).len() < 1.0e-9 &&
          axis.cross(f.origin - frame.origin).len() < 1.0e-9 * radius
        })
      })
    guard joined else { continue }
    let size = match c.2 {
      Round(r) => r
      Flat(_, on_wall) => on_wall
    }
    let edge = at(self.edges, c.1)
    let mut far = 0.0
    for l in at(self.faces, wall).loops {
      for q in l {
        let ends = at(self.edges, q.edge).ends
        for v in [ends.0, ends.1] {
          far = fmax(far, edge.distance_to(at(self.vertices, v).point))
        }
      }
    }
    if far <= size {
      return true
    }
  }
  false
}

///|
/// How far the place `p` lies from an edge.
fn DEdge::distance_to(
  self : DEdge,
  p : @values.Vec3,
) -> Double raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let mut best = @double.infinity
  let mut t = t0
  for k in 0..<=64 {
    let s = t0 + (t1 - t0) * k.to_double() / 64.0
    let far = (curve_at(curve, s).0 - p).len()
    if far < best {
      best = far
      t = s
    }
  }
  for _ in 0..<20 {
    let (q, d) = curve_at(curve, t)
    guard d.dot(d) > 0.0 else { break }
    t = fmin(fmax(t + (p - q).dot(d) / d.dot(d), t0), t1)
  }
  fmin(best, (curve_at(curve, t).0 - p).len())
}

///|
/// The run blended with the seam of a wall of its elsewhere.
fn blend_unseamed(
  draft : Draft,
  before : Double,
  run : Array[(Int32, Int32, Cut)],
  beside~ : Bool = false,
) -> Dressed raise DressError {
  let no = () => NotCovered("a wall whose seam stays where it is")
  let walls : Array[Int32] = []
  for c in run {
    let (a, b) = draft.edge_faces(c.1)
    for f in [a, b] {
      if at(draft.faces, f).surface is Cylinder(..) && !walls.contains(f) {
        walls.push(f)
      }
    }
  }
  guard walls.get(0) is Some(wall) else { raise no() }
  guard draft.unseamed(wall, run.map(c => c.1)) is Some((draft, gone)) else {
    raise no()
  }
  let left : Array[(Int32, Int32, Cut)] = []
  for c in run {
    let edge = gone.get(c.1).unwrap_or(c.1)
    if !left.iter().any(o => o.1 == edge) {
      left.push((c.0, edge, c.2))
    }
  }
  // the same body still
  let (same, _) = draft.measure()
  guard (same - before).abs() <= 1.0e-9 * before.abs() else { raise no() }
  let made = blend_canals_on(draft, before, left, beside~)
  // by the edges as they were picked
  let faces = made.faces.map(f => {
    match f {
      Blend(edge~, pick~) => {
        for c in run {
          if gone.get(c.1).unwrap_or(c.1) == edge {
            return Blend(edge=c.1, pick~)
          }
        }
        f
      }
      _ => f
    }
  })
  { ..made, faces, }
}

///|
fn blend_canals_on(
  draft : Draft,
  before : Double,
  run : Array[(Int32, Int32, Cut)],
  beside~ : Bool = false,
) -> Dressed raise DressError {
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let run = draft.made_whole(run)
  let canals = draft.canals(run, beside~)
  let first = at(canals, 0)
  let flat = first.flat
  for c in canals {
    guard same_cut(c.cut, first.cut) && c.convex == first.convex else {
      raise NotCovered("blends of several kinds along one curved edge")
    }
  }
  let picked = run.map(c => c.1)
  let mut off = 0.0
  for edge in picked {
    off = fmax(off, draft.edge_off(edge))
  }
  // the runs' ends
  let meets : Map[Int32, Int32] = Map([])
  for edge in picked {
    let (a, b) = at(draft.edges, edge).ends
    for v in [a, b] {
      meets[v] = meets.get(v).unwrap_or(0) + 1
    }
  }
  guard meets.values().all(n => n <= 2) else {
    raise NotCovered("curved edges that branch")
  }
  let used = draft.edges.map(_ => false)
  for f in draft.faces {
    for l in f.loops {
      for q in l {
        used[q.edge] = true
      }
    }
  }
  let others = (v : Int32) => {
    let out : Array[Int32] = []
    for i, e in draft.edges {
      if used.get(i) == Some(true) &&
        (e.ends.0 == v || e.ends.1 == v) &&
        !picked.contains(i) {
        out.push(i)
      }
    }
    out
  }
  // each edge's own ends: the plane of the face it ends on
  let planes : Array[Array[EndFace?]] = canals.map(c => {
    let (a, b) = at(draft.edges, c.edge).ends
    [a, b].map(v => {
      guard meets.get(v) == Some(1) else { return None }
      let rest = others(v)
      if rest.length() == 3 {
        return Some(draft.smooth_end(c, v, rest))
      }
      guard rest is [x, y] && x != y else {
        raise NotCovered("a blend that ends where other than three faces meet")
      }
      let mut end : Int32? = None
      for f in [draft.edge_faces(x).0, draft.edge_faces(x).1] {
        let (g, h) = draft.edge_faces(y)
        if f == g || f == h {
          end = Some(f)
        }
      }
      guard end is Some(f) && f != c.flat && f != c.wall else {
        raise NotCovered("a blend that ends where other than three faces meet")
      }
      let stop = draft.end_face(f)
      Some(
        if draft.runs_into(c, v, stop) {
          { ..stop, next: Some((f, at(draft.edges, x))), }
        } else {
          stop
        },
      )
    })
  })
  let mitres = draft.mitres(canals, others)
  // how far past its edge, or short of it, each blend runs
  let canals = canals.mapi((k, c) => {
    let mut low = 0.0
    let mut high = 1.0
    // what the wall has of it
    let (us, vs) = surface_breaks(c.surface)
    let knots = if c.swapped { vs } else { us }
    let part = (k : Double) => (k - c.start) / (c.end - c.start)
    let a = part(at(knots, 0))
    let b = part(at(knots, knots.length() - 1))
    let (least, most) = (fmin(a, b), fmax(a, b))
    for j, plane in at(planes, k) {
      guard plane is Some(stop) else { continue }
      let s0 = j.to_double()
      let mut a = s0
      let mut b = s0
      let on_wall = (part(c.whole.0), part(c.whole.1))
      // (two free walls keep to their common edge only as well as they were fitted)
      let slack = if c.own is Some(_) { 1.0e-6 } else { 1.0e-9 }
      for i in 0..<=64 {
        let x = i.to_double() / 64.0
        let s = root_near(
          s => (stop.off)(c.place(s, x)),
          s0,
          if stop.within() && j == 0 {
            0.0
          } else {
            fmin(least, 0.0)
          },
          if stop.within() && j == 1 {
            1.0
          } else {
            fmax(most, 1.0)
          },
        )
        a = fmin(a, s)
        b = fmax(b, s)
        guard i < 64 ||
          (
            s >= fmin(on_wall.0, on_wall.1) - slack &&
            s <= fmax(on_wall.0, on_wall.1) + slack
          ) else {
          raise NotCovered("a blend that ends across its wall's seam")
        }
      }
      let room = 0.02 * (b - a)
      low = fmin(low, if a < -1.0e-12 { a - room } else { a })
      high = fmax(high, if b > 1.0 + 1.0e-12 { b + room } else { b })
      if !c.ruled && !stop.within() {
        // the chord of a curved wall may reach the face a little later than the wall
        if j == 0 {
          low = fmin(low, -0.001)
        } else {
          high = fmax(high, 1.001)
        }
      }
    }
    for m in mitres {
      guard m.reach(k) is Some((a, b)) else { continue }
      let room = 0.02 * (b - a)
      low = fmin(low, if a < -1.0e-12 { a - room } else { a })
      high = fmax(high, if b > 1.0 + 1.0e-12 { b + room } else { b })
    }
    // (a piece that short is none to fit)
    if low < 0.0 {
      low = fmax(fmin(low, -0.03), fmin(least, low))
    }
    if high > 1.0 {
      high = fmin(fmax(high, 1.03), fmax(most, high))
    }
    let long = c.end - c.start
    let from = if low < 0.0 { c.start + long * low } else { c.start }
    let to = if high > 1.0 { c.start + long * high } else { c.end }
    guard low >= least - 1.0e-12 && high <= most + 1.0e-12 else {
      raise NotCovered("a blend that ends across its wall's seam")
    }
    { ..c, from, to, found: Map([]), }
  })
  let ribs = canals.map(c => c.ribs())
  let square = (c : Canal, j : Int32) => {
    ((if j == 0 { c.start } else { c.end }) - c.from) / (c.to - c.from)
  }
  // the sections at the ends, and what they cut back
  let trimmed : Map[Int32, Bool] = Map([])
  let cut_back = (edge : Int32, old : Int32, to : Int32) => {
    draft.cut_back(edge, old, to)
    trimmed[edge] = true
  }
  let ends_at : Map[Int32, CanalEnd] = Map([])
  let corners : Map[(Int32, Int32), CanalEnd] = Map([])
  let bridges : Array[Bridge] = []
  let mut volume = 0.0
  for m in mitres {
    volume += draft.cut_corner(
      m, canals, ribs, cut_back, corners, bridges, tolerance,
    )
  }
  let sides : Array[Array[CanalEnd]] = []
  for k, c in canals {
    let rib = at(ribs, k)
    let (a, b) = at(draft.edges, c.edge).ends
    let mine : Array[CanalEnd] = []
    let mut own = c.between(rib, square(c, 0), square(c, 1))
    let sign = if own > 0.0 { 1.0 } else { -1.0 }
    for j, v in [a, b] {
      let s0 = square(c, j)
      if corners.get((k, j)) is Some(end) {
        mine.push(end)
        continue
      }
      match at(at(planes, k), j) {
        None => {
          let section = c.station(s0)
          if ends_at.get(v) is Some(end) {
            let near = (v : Int32, p : @values.Vec3) => {
              (at(draft.vertices, v).point - p).len() < 1.0e-6
            }
            guard near(end.vertices.0, section.p) &&
              near(end.vertices.1, section.q) else {
              raise NotCovered("a curved edge whose wall turns a corner")
            }
            mine.push(end)
            continue
          }
          let rest = others(v)
          let p = draft.vertex(section.p, tolerance)
          let q = draft.vertex(section.q, tolerance)
          for edge in rest {
            cut_back(edge, v, q)
          }
          let across = draft.edge({
            curve: match c.cut {
              Round(_) => quarter(section.p, section.m, section.q, section.w)
              Flat(_, _) => Line(start=section.p, end=section.q)
            },
            nurbs: None,
            interval: (0.0, 1.0),
            ends: (p, q),
            tolerance,
          })
          let end : CanalEnd = {
            vertices: (p, q),
            across,
            slant: None,
            face: None,
            on_face: None,
            parts: [],
          }
          ends_at[v] = end
          mine.push(end)
        }
        Some(stop) => {
          let face = stop.face
          let known : Map[Int64, Double] = Map([])
          let low = if stop.within() && j == 0 { s0 } else { 0.0 }
          let high = if stop.within() && j == 1 { s0 } else { 1.0 }
          let slant = (x : Double) => {
            let key = x.reinterpret_as_int64()
            match known.get(key) {
              Some(s) => s
              None => {
                let s = root_near(s => (stop.off)(c.place(s, x)), s0, low, high)
                known[key] = s
                s
              }
            }
          }
          let p = draft.vertex(c.place(slant(0.0), 0.0), tolerance)
          let q = draft.vertex(c.place(slant(1.0), 1.0), tolerance)
          for edge in others(v) {
            let (f, g) = draft.edge_faces(edge)
            cut_back(edge, v, if f == flat || g == flat { p } else { q })
          }
          let (knots, points) = fitted(x => c.place(slant(x), x))
          let across = draft.edge({
            curve: Spline(knots~, points~),
            nurbs: None,
            interval: (0.0, 1.0),
            ends: (p, q),
            tolerance,
          })
          let on_face = match stop.wall {
            None => None
            Some(wall) => {
              let old = at(draft.vertices, v).point
              let place = (x : Double) => c.place(slant(x), x)
              Some(
                wall.trace(stop.domain, place, old) catch {
                  // where the wall's own pieces are short
                  NotCovered(why) if why.contains("too short to fit") =>
                    wall.trace(stop.domain, place, old, short=true)
                  e => raise e
                },
              )
            }
          }
          let end : CanalEnd = {
            vertices: (p, q),
            across,
            slant: Some(slant),
            face: Some(face),
            on_face,
            parts: [],
          }
          ends_at[v] = end
          mine.push(end)
          let past = c.wedge(
            rib,
            s0,
            stop.off,
            low~,
            high~,
            within=stop.within(),
          )
          own += if j == 0 { -past } else { past }
        }
      }
    }
    volume += own * sign
    sides.push(mine)
  }
  // the rails
  let rails : Array[Array[CanalPart]] = []
  for k, c in canals {
    let rib = at(ribs, k)
    let ends = at(sides, k)
    let (a, b) = (at(ends, 0), at(ends, 1))
    let reach = (x : Double) => {
      let stop = (e : CanalEnd, j : Int32) => {
        match e.slant {
          Some(f) => f(x)
          None => square(c, j)
        }
      }
      (stop(a, 0), stop(b, 1))
    }
    rails.push(draft.stretches(c, rib, reach(0.0), reach(1.0), a, b, tolerance))
  }
  // the old faces
  let beside : Array[Int32] = [flat]
  for i, f in draft.faces.copy() {
    let mut changed = false
    let loops = f.loops.map(l => {
      let out : Array[DUse] = []
      for q in l {
        if place_of(picked, e => e == q.edge) is Some(k) {
          changed = true
          let c = at(canals, k)
          let parts = if q.forward { at(rails, k) } else { at(rails, k).rev() }
          if i == c.flat {
            for part in parts {
              let on_flat = part.on_flat.1
              out.push({
                edge: on_flat,
                forward: q.forward,
                pcurve: plane_pcurve(f.surface, at(draft.edges, on_flat)),
              })
            }
          } else {
            let rib = at(ribs, k)
            let on_plane = f.surface is Plane(..)
            let pcurve : @brep.Curve2 = Spline(
              knots=rib.knots,
              points=rib.wall.map(p => {
                if c.swapped {
                  v2(p.y, p.x)
                } else {
                  v2(p.x, p.y)
                }
              }),
            )
            if !beside.contains(i) {
              beside.push(i)
            }
            for part in parts {
              let (rq, on_wall) = part.on_wall
              out.push({
                edge: on_wall,
                forward: q.forward,
                pcurve: if on_plane {
                  plane_pcurve(f.surface, at(draft.edges, on_wall))
                } else {
                  recut(pcurve, rq)
                },
              })
            }
          }
        } else if trimmed.contains(q.edge) {
          changed = true
          let e = at(draft.edges, q.edge)
          out.push({ ..q, pcurve: f.recut_use(q.pcurve, e), })
        } else {
          out.push(q)
        }
      }
      // the edges across the ends on this face
      let whole : Array[DUse] = []
      for p, q in out {
        whole.push(q)
        let next = at(out, (p + 1) % out.length())
        let from = q.end(draft)
        let to = next.start(draft)
        for b in bridges {
          guard b.face == i && from != to else { continue }
          let forward = b.ends == (from, to)
          guard forward || b.ends == (to, from) else { continue }
          changed = true
          whole.push({
            edge: b.edge,
            forward,
            pcurve: b.on_wall(f, canals, draft),
          })
        }
        for end in ends_at.values() {
          guard end.face == Some(i) && from != to else { continue }
          let forward = end.vertices == (from, to)
          if forward || end.vertices == (to, from) {
            changed = true
            if !beside.contains(i) {
              beside.push(i)
            }
            whole.push({
              edge: end.across,
              forward,
              pcurve: match end.on_face {
                Some(c) => c
                None => plane_pcurve(f.surface, at(draft.edges, end.across))
              },
            })
          }
        }
      }
      whole
    })
    if changed {
      check_loops_apart(loops)
      let made : DFace = { ..f, loops, }
      draft.faces[i] = if f.surface is Plane(..) {
        made
      } else {
        made.reaching()
      }
    }
  }
  // the blends' own faces
  for k, c in canals {
    let rib = at(ribs, k)
    let ends = at(sides, k)
    let middle = c.station(0.5 * (square(c, 0) + square(c, 1)))
    let along = {
      let (_, d) = curve_at(
        Spline(knots=rib.knots, points=rib.e),
        0.5 * (square(c, 0) + square(c, 1)),
      )
      d
    }
    // the way out of the body at a ridge is towards the edge, at a valley away from it
    let half = middle.p.scale(0.5) + middle.q.scale(0.5)
    let out = if c.convex { middle.e - half } else { half - middle.e }
    let from_flat = along.cross(middle.q - middle.p).dot(out) > 0.0
    let x_of = (x : Double) => if from_flat { x } else { 1.0 - x }
    let row = (points : Array[@values.Vec3], i : Int32) => {
      weighted(at(points, i), 1.0)
    }
    let net : Array[Array[@geom.HPoint]] = []
    for i in 0..<rib.p.length() {
      let line = match c.cut {
        Flat(_, _) => [row(rib.p, i), row(rib.q, i)]
        Round(_) => {
          let m = at(rib.m, i)
          let mid : @geom.HPoint = {
            x: m.x,
            y: m.y,
            z: m.z,
            w: at(rib.w, i).x,
          }
          [row(rib.p, i), mid, row(rib.q, i)]
        }
      }
      net.push(if from_flat { line } else { line.rev() })
    }
    let rail = (edge : Int32, r : (Double, Double), x : Double, forward) => {
      let use_ : DUse = {
        edge,
        forward,
        pcurve: straight2(r, v2(r.0, x_of(x)), v2(r.1, x_of(x))),
      }
      use_
    }
    let across = (j : Int32) => {
      let e = at(ends, j)
      let forward = (j == 1) == from_flat
      if !e.parts.is_empty() {
        let uses = e.parts.map(p => {
          let use_ : DUse = {
            edge: p.edge,
            forward,
            pcurve: Spline(
              knots=p.knots,
              points=p.points.map(p => v2(p.x, x_of(p.y))),
            ),
          }
          use_
        })
        return if forward { uses } else { uses.rev() }
      }
      let use_ : DUse = {
        edge: e.across,
        forward,
        pcurve: match e.slant {
          None => {
            let s = square(c, j)
            straight2((0.0, 1.0), v2(s, x_of(0.0)), v2(s, x_of(1.0)))
          }
          Some(slant) => {
            let (knots, points) = fitted(x => v3(slant(x), x_of(x), 0.0))
            Spline(knots~, points=points.map(p => v2(p.x, p.y)))
          }
        },
      }
      [use_]
    }
    let (pick, edge, _) = at(run, k)
    // a face for each part of it that doesn't turn, all on the one surface (they count as one)
    for part in at(rails, k) {
      let at_crease = (crease : (Double, Int32)?, j : Int32) => {
        guard crease is Some((s, edge)) else { return across(j) }
        let use_ : DUse = {
          edge,
          forward: (j == 1) == from_flat,
          pcurve: straight2((0.0, 1.0), v2(s, x_of(0.0)), v2(s, x_of(1.0))),
        }
        [use_]
      }
      let a = rail(part.on_flat.1, part.on_flat.0, 0.0, from_flat)
      let b = rail(part.on_wall.1, part.on_wall.0, 1.0, !from_flat)
      let (low, high) = (at_crease(part.low, 0), at_crease(part.high, 1))
      let loop_ = if from_flat {
        [a, ..high, b, ..low]
      } else {
        [b, ..high, a, ..low]
      }
      let from = if part.low is Some((s, _)) { s } else { 0.0 }
      let to = if part.high is Some((s, _)) { s } else { 1.0 }
      draft.faces.push({
        surface: RationalSpline(
          u_knots=rib.knots,
          v_knots=match c.cut {
            Round(_) => [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
            Flat(_, _) => [0.0, 0.0, 1.0, 1.0]
          },
          homogeneous=net,
        ),
        nurbs: None,
        domain: ((from, to), (0.0, 1.0)),
        loops: [loop_],
        forward: true,
        from: Blend(edge~, pick~),
      })
    }
  }
  if first.cut is Flat(_, _) {
    for i, f in draft.faces {
      if f.from is Blend(edge~, ..) && picked.contains(edge) {
        let mut laid = f.laid_flat(draft)
        for c in canals {
          if c.edge == edge &&
            at(draft.faces, c.wall).surface
            is (Sphere(frame~, ..) | Torus(frame~, ..) | Cone(frame~, ..)) {
            laid = laid.laid_on_cone(frame, c.normal, c.origin)
          }
        }
        draft.faces[i] = laid
      }
    }
  }
  let expected = if first.convex { before - volume } else { before + volume }
  // the face a wall goes on in is by the blend's end, yet in none of the spaces: up to the end
  // face the last one's, the others' only on their walls' outer sides
  let onward : Array[Int32] = []
  let taken : Array[Taken] = []
  for k, stops in planes {
    for j, stop in stops {
      guard stop is Some(stop) && stop.next is Some((next, seam)) else {
        continue
      }
      if next == stop.face {
        continue
      }
      onward.push(next)
      let spaces : Array[(@values.Vec3) -> Double raise DressError] = []
      for l, c in canals {
        let whole = canal_taken([c], [at(ribs, l)], [])
        let side = if l == k {
          let past = stop.beyond(c.place(square(c, j), 0.5))
          match c.past_seam(at(ribs, l), seam, square(c, j)) {
            Some(over) => p => fmax(past(p), over(p))
            None => past
          }
        } else {
          let middle = c.place(0.5 * (square(c, 0) + square(c, 1)), 0.5)
          let out = draft.end_face(c.wall).beyond(middle)
          p => -out(p)
        }
        spaces.push(p => fmax((whole.depth)(p), side(p)))
      }
      taken.push({
        depth: p => {
          let mut near = @double.infinity
          for space in spaces {
            near = fmin(near, space(p))
          }
          near
        },
        size: canal_taken(canals, ribs, []).size,
        beside: Array::makei(draft.faces.length(), i => i).filter(i => i != next),
        seams: false,
      })
    }
  }
  draft.check_clear([canal_taken(canals, ribs, [..beside, ..onward]), ..taken])
  // The body as it was is known only as well as its walls' outlines follow the edges there: a
  // ten-millionth off all along, or as far as the edges are off, at the body's far side.
  let (lo, hi) = bounds(draft)
  let mut long = 0.0
  for rib in ribs {
    long += length_of(Spline(knots=rib.knots, points=rib.e), 0.0, 1.0)
  }
  let slack = 1.0e-9 * before.abs() +
    fmin(
      fmax(1.0e-7, off) * long * (hi - lo).len() / 3.0,
      1.0e-3 * volume.abs(),
    )
  draft.checked(v => (v - expected).abs() <= slack)
}

///|
/// The space the blends take, and some round it: as deep off the flat face as they go, and as
/// far from the edge.
fn canal_taken(
  canals : Array[Canal],
  ribs : Array[Ribs],
  beside : Array[Int32],
) -> Taken raise DressError {
  let c = at(canals, 0)
  let edge : Array[(@values.Vec3, @values.Vec3)] = []
  let mut far = 0.0
  let mut deep = 0.0
  let mut sag = 0.0
  for k, c in canals {
    let rib = at(ribs, k)
    let place = (points : Array[@values.Vec3], s : Double) => {
      curve_at(Spline(knots=rib.knots, points~), s).0
    }
    let mut last = place(rib.e, 0.0)
    for i in 0..<=128 {
      let s = i.to_double() / 128.0
      let e = place(rib.e, s)
      let q = place(rib.q, s)
      far = fmax(far, fmax((place(rib.p, s) - e).len(), (q - e).len()))
      deep = fmax(deep, (q - c.origin).dot(c.normal).abs())
      if i > 0 {
        let middle = place(rib.e, s - 1.0 / 256.0)
        sag = fmax(sag, to_segment(middle, last, e))
        edge.push((last, e))
      }
      last = e
    }
  }
  let side = if c.convex { -1.0 } else { 1.0 }
  let reach = far + 2.0 * sag
  {
    depth: q => {
      let h = side * (q - c.origin).dot(c.normal)
      let slab = fmax(-h, h - deep)
      // (a place in the flat face's own plane is as far as it is from the edge, whatever the
      // last digits of `h`)
      if slab > reach {
        return slab
      }
      let mut near = @double.infinity
      for e in edge {
        near = fmin(near, to_segment(q, e.0, e.1))
      }
      fmax(slab, near - reach)
    },
    size: far,
    seams: false,
    beside,
  }
}

///|
/// How far a place is past the seam a blend ends on, at `s`, where all of the blend up to there
/// is on this side of it.
fn Canal::past_seam(
  self : Canal,
  ribs : Ribs,
  seam : DEdge,
  s : Double,
) -> ((@values.Vec3) -> Double raise DressError)? raise DressError {
  let k = self.station(s)
  let (_, _, _, normal) = self.wall_at(k.along, k.across_e)
  let middle = self.station(0.5)
  guard seam.past(k.e, normal, k.e - middle.e) is Some(past) else {
    return None
  }
  let other = if s < 0.5 { 1.0 } else { 0.0 }
  let slack = 1.0e-7 * (k.q - k.e).len()
  for i in 0..<=64 {
    let z = s + (other - s) * i.to_double() / 64.0
    let (e, _) = ribs.place(self.cut, z, 0.0)
    guard past(e) <= slack else { return None }
    for j in 0..<=8 {
      let (_, p) = ribs.place(self.cut, z, j.to_double() / 8.0)
      guard past(p) <= slack else { return None }
    }
  }
  Some(past)
}
