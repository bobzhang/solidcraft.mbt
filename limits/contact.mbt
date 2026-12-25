// Contact sets: a drive goes on until parts of a set would pass into each other
// (`drive_with_contact_within` of `crates/engine/src/cmd/motion.rs` and `ContactGeometry` of
// `contact_sweep.rs`).

///|
/// The most the joints may turn between two positions that are looked at.
const STRETCH_TURN : Double = 0.17453292519943295

///|
/// Most steps in closing in on a contact.
const MOST_ADVANCES = 200

///|
/// Most places looked at for others that met before.
const MOST_LOOKS = 128

///|
/// Two bodies in each other; for flat parts, the layers that are.
priv struct Hit {
  pair : Pair
  met : @flats.Met?
}

///|
/// Where the bodies stand a part of the way along.
priv struct Stand {
  t : Double
  frames : Array[@joints.Mat]
}

///|
priv struct Contact {
  geometry : Geometry
  place : (Double) -> (@joints.Setting, @joints.Assembly) raise @joints.JointError
  /// How near flat parts are taken as touching.
  touch : Double
  scale : Double
  mut volumes : Int32
  mut advances : Int32
  mut looks : Int32
}

///|
/// How far along a drive the parts of `sets` first touch, and the two that do. `place` gives the
/// design a part of the way along, from 0 to 1. None where nothing stops it, and where parts are in
/// each other at the start: they may be driven out.
pub fn Scene::first_contact(
  self : Scene,
  sets : Array[Array[UInt64]],
  place : (Double) -> (@joints.Setting, @joints.Assembly) raise @joints.JointError,
) -> @joints.Touch? raise @joints.JointError {
  guard Contact::of(self, sets, place) is Some(contact) else { return None }
  contact.look()
}

///|
/// None without two parts to check against each other.
fn Contact::of(
  scene : Scene,
  sets : Array[Array[UInt64]],
  place : (Double) -> (@joints.Setting, @joints.Assembly) raise @joints.JointError,
) -> Contact? raise @joints.JointError {
  let geometry = Geometry::of_sets(scene, sets)
  if geometry.pairs.is_empty() {
    return None
  }
  let mut scale = 1.0
  for i in 0..<geometry.bodies.length() {
    scale = fmax(scale, geometry.solid(i).size)
  }
  Some({
    geometry,
    place,
    touch: fmin(1.0e-6 * scale, 1.0e-3),
    scale,
    volumes: 0,
    advances: MOST_ADVANCES,
    looks: MOST_LOOKS,
  })
}

///|
/// The occurrences of each contact set that counts now.
pub fn Scene::contact_sets(
  self : Scene,
  assembly : @joints.Assembly,
) -> Array[Array[UInt64]] {
  let placed = (id : UInt64) => !self.setting.inactive.contains(id)
  let rest = assembly.rest
  if rest.get("contact_all") is Some(True) {
    return [self.setting.parts.map(p => p.id).filter(placed)]
  }
  guard rest.get("contact_sets") is Some(Array(sets)) else { return [] }
  sets.filter_map(set => {
    guard set is Object({ "occurrences": Array(ids), .. } as set) &&
      !(set.get("suppressed") is Some(True)) else {
      return None
    }
    Some(
      ids.filter_map(id => {
        if id is Number(id, ..) {
          Some(id.to_uint64())
        } else {
          None
        }
      }),
    )
  })
}

///|
/// The parts of `sets` that go into each other where they are now, deeper than a check of contact
/// lets pass (`contact.check`).
pub fn Scene::contacts(
  self : Scene,
  sets : Array[Array[UInt64]],
) -> Array[(String, String)] raise @joints.JointError {
  let here = (self.setting, self.assembly)
  // The order in which the design's placements are listed: the parts of one, then those in the last.
  let place : Map[Array[UInt64], Int32] = Map([([], 0)])
  let stack : Array[(UInt64, Array[UInt64])] = [(0, [])]
  while stack.pop() is Some((component, path)) &&
        place.length() < MOST_PLACEMENTS {
    for part in self.setting.parts {
      if part.parent == component && !self.setting.inactive.contains(part.id) {
        let path = [..path, part.id]
        place[path] = place.length()
        stack.push((part.component, path))
      }
    }
  }
  let out = []
  for set in sets {
    guard Contact::of(self, [set], _ => here) is Some(contact) else { continue }
    let order = Array::makei(contact.geometry.bodies.length(), i => {
      let body = contact.geometry.bodies[i]
      (place.get(body.path).unwrap_or(0), body.solid, i)
    })
    order.sort()
    let at = Array::make(order.length(), 0)
    for i, one in order {
      at[one.2] = i
    }
    let among = contact.geometry.pairs.map(pair => {
      if at[pair.a] < at[pair.b] {
        pair
      } else {
        { a: pair.b, b: pair.a, ma: pair.mb, mb: pair.ma, }
      }
    })
    among.sort_by_key(pair => (at[pair.a], at[pair.b]))
    let checked = { ..contact, touch: 1.0e-4 * contact.scale, }
    for hit in checked.hits(contact.stand(0.0).0.frames, among~) {
      let two = (hit.pair.ma.name, hit.pair.mb.name)
      if !out.contains(two) {
        out.push(two)
      }
    }
  }
  out
}

///|
/// The bodies under the sets, paired where they are under different members of one.
fn Geometry::of_sets(
  scene : Scene,
  sets : Array[Array[UInt64]],
) -> Geometry raise @joints.JointError {
  let all = Set::from_iter(sets.iter().flat_map(s => s.iter())).to_array()
  let geometry = Geometry::of(
    scene,
    all,
    None,
    "take fewer parts in contact sets",
  )
  let name = (id : UInt64) => {
    match scene.setting.parts.iter().find_first(p => p.id == id) {
      Some(p) => p.name
      None => ""
    }
  }
  let tagged = sets.map(set => {
    geometry.bodies.map(b => {
      match b.path.rev_iter().find_first(id => set.contains(id)) {
        Some(id) => Some(Member::{ key: Occurrence(id), name: name(id), })
        None =>
          if b.path.is_empty() && set.contains(0) {
            let name = scene.solids[b.solid].name
            Some({ key: RootBody(name), name, })
          } else {
            None
          }
      }
    })
  })
  let pairs : Array[Pair] = []
  for a in 0..<geometry.bodies.length() {
    for b in (a + 1)..<geometry.bodies.length() {
      for members in tagged {
        if members[a] is Some(ma) && members[b] is Some(mb) && ma.key != mb.key {
          pairs.push({ a, b, ma, mb, })
          break
        }
      }
    }
  }
  { ..geometry, pairs, }
}

///|
fn Contact::stand(
  self : Contact,
  t : Double,
) -> (Stand, @joints.Assembly) raise @joints.JointError {
  let (setting, assembly) = (self.place)(t)
  ({ t, frames: self.geometry.frames({ setting, assembly, }), }, assembly)
}

///|
/// The pairs that are in each other: all, or the first found; `clear` has frames where every pair
/// was found clear, and a pair that stands as it stood there still is.
fn Contact::hits(
  self : Contact,
  frames : Array[@joints.Mat],
  clear? : Array[@joints.Mat],
  among? : Array[Pair],
  first~ : Bool = false,
) -> Array[Hit] raise @joints.JointError {
  let geometry = self.geometry
  let boxes = Array::makei(frames.length(), i => {
    carried(geometry.solid(i).box, frames[i])
  })
  let out = []
  for pair in among.unwrap_or(geometry.pairs) {
    if !boxes[pair.a].meets(boxes[pair.b]) {
      continue
    }
    if clear is Some(clear) && !moved(pair, clear, frames) {
      continue
    }
    if self.flats(pair, frames) is Some(two) &&
      two.overlap(self.touch) is Some(met) {
      if !met.is_empty() {
        out.push({ pair, met: Some(met), })
      }
    } else {
      self.volumes += 1
      if self.volumes > MOST_VOLUMES {
        raise too_much(
          "motion exceeds contact sweep intersection budget; simplify the contact set or use smaller increments",
        )
      }
      let volume = geometry.shared(pair, frames, 0.0) catch {
        NotCovered(why) | Invalid(why) =>
          raise @joints.JointError::NotCovered(
            "whether \{pair.ma.name} and \{pair.mb.name} pass into each other (\{why})",
          )
        e => raise e
      }
      if volume > 0.0 {
        out.push({ pair, met: None, })
      }
    }
    if first && !out.is_empty() {
      break
    }
  }
  out
}

///|
fn Contact::flats(
  self : Contact,
  pair : Pair,
  frames : Array[@joints.Mat],
) -> @flats.Flats? {
  let outlines = (i : Int32) => {
    (self.geometry.scene.outlines)(self.geometry.bodies[i].solid)
  }
  @flats.Flats::of(
    outlines(pair.a),
    frames[pair.a],
    outlines(pair.b),
    frames[pair.b],
  )
}

///|
fn corners(box : @geom.Aabb3) -> Array[@values.Vec3] {
  Array::makei(8, c => {
    let pick = (bit : Int32, lo : Double, hi : Double) => {
      if (c & bit) == 0 {
        lo
      } else {
        hi
      }
    }
    @values.vec3(
      pick(1, box.min.x, box.max.x),
      pick(2, box.min.y, box.max.y),
      pick(4, box.min.z, box.max.z),
    )
  })
}

///|
/// How far a point of a pair's bodies comes nearer the other body at most.
fn Contact::travel(
  self : Contact,
  pair : Pair,
  from : Array[@joints.Mat],
  to : Array[@joints.Mat],
) -> Double {
  let mut both = 0.0
  for i in [pair.a, pair.b] {
    let mut far = 0.0
    for c in corners(self.geometry.solid(i).box) {
      far = fmax(far, (from[i].point(c) - to[i].point(c)).len())
    }
    both += far
  }
  both
}

///|
/// How far the second body of a pair moves against the first, by the corners of its box.
fn Contact::relative_travel(
  self : Contact,
  pair : Pair,
  from : Array[@joints.Mat],
  to : Array[@joints.Mat],
) -> Double {
  guard from[pair.a].inverse() is Some(a0) && to[pair.a].inverse() is Some(a1) else {
    return @double.infinity
  }
  let (r0, r1) = (a0.times(from[pair.b]), a1.times(to[pair.b]))
  let mut far = 0.0
  for c in corners(self.geometry.solid(pair.b).box) {
    far = fmax(far, (r0.point(c) - r1.point(c)).len())
  }
  far
}

///|
/// How much of what one stretch of a drive may move its pairs the way through `path` takes: up to 1,
/// looking at its two ends covers it (`stretch_share`).
fn Contact::share(
  self : Contact,
  path : Array[(Array[@joints.Mat], Array[(Bool, Double)])],
  spacings : Double,
) -> Double {
  let mut turn = 0.0
  for k in 1..<path.length() {
    for i, v in path[k].1 {
      if v.0 {
        turn += (v.1 - path[k - 1].1[i].1).abs()
      }
    }
  }
  let half = 0.5 * fmin(turn, PI)
  let arc = if half > 1.0e-9 { half / @det.sin(half) } else { 1.0 }
  let mut most = turn / STRETCH_TURN
  let geometry = self.geometry
  let from = path[0].0
  for pair in geometry.pairs {
    let mut travel = 0.0
    for k in 1..<path.length() {
      travel += self.relative_travel(pair, path[k - 1].0, path[k].0)
    }
    if travel > 0.0 {
      let travel = travel * arc
      let spacing = fmin(geometry.step, travel / fmax(spacings, 1.0))
      let gap = match from[pair.a].inverse() {
        Some(into) =>
          geometry.solid(pair.a).box.distance_to_box(
            carried(geometry.solid(pair.b).box, into.times(from[pair.b])),
          )
        None => 0.0
      }
      most = fmax(most, travel / (spacing + gap))
    }
  }
  most
}

///|
/// The joints' values, each marked whether it is an angle.
fn values_of(assembly : @joints.Assembly) -> Array[(Bool, Double)] {
  let all = assembly.joint_values()
  let out = []
  for j in assembly.joints {
    if !j.suppressed {
      for i in 0..<j.kind.dofs().length() {
        let v = match all.get(j.id) {
          Some(q) => q.get(i).unwrap_or(0.0)
          None => 0.0
        }
        out.push((j.kind.is_angle(i), v))
      }
    }
  }
  out
}

///|
/// Whether every value goes one way from `a` through `m` to `b`.
fn one_way(
  a : Array[(Bool, Double)],
  m : Array[(Bool, Double)],
  b : Array[(Bool, Double)],
) -> Bool {
  for i in 0..<a.length() {
    let (there, back) = (m[i].1 - a[i].1, b[i].1 - m[i].1)
    if there * back < 0.0 && fmin(there.abs(), back.abs()) > 1.0e-9 {
      return false
    }
  }
  true
}

///|
fn Contact::look(self : Contact) -> @joints.Touch? raise @joints.JointError {
  let pose = (t : Double) => {
    let (setting, assembly) = (self.place)(t)
    Pose::{ setting, assembly, }
  }
  let (start, end) = (pose(0.0), pose(1.0))
  let (grid, budget) = self.geometry.samples(start, end)
  let finest = 1.0 / grid
  let clear = self.geometry.frames(start)
  if !self.hits(clear, first=true).is_empty() {
    return None
  }
  let at_end = (self.geometry.frames(end), values_of(end.assembly))
  let mut lo = 0.0
  let mut at = (clear, values_of(start.assembly))
  let look = (t : Double) => {
    let (stand, assembly) = self.stand(t)
    (stand.frames, values_of(assembly))
  }
  let whole = self.share([at, at_end], grid)
  let mut ahead = if whole > 0.0 { fmin(0.9 / whole, 1.0) } else { 1.0 }
  let mut checked = 0
  // The last stretch was cut where a joint turns back: the next is not let grow across it.
  let mut turned_back = false
  // The nearest place known to have parts in each other. Between `lo` and it the place of the even
  // spacing nearest the middle is looked at, until none is left between.
  let mut bad : (Double, Array[Hit])? = None
  let mut rest_at : Double? = None
  let mut rest_known = false
  while lo < 1.0 {
    let mut next = None
    if bad is Some((b, hits)) {
      let first = (lo * grid + 1.0e-9).floor() + 1.0
      let last = (b * grid - 1.0e-9).ceil() - 1.0
      if first > last {
        let there = self.stand(b).0
        let from : Stand = { t: lo, frames: at.0, }
        let resting = rest_at == Some(lo) &&
          (rest_known || self.at_rest(from.frames, there.frames, hits))
        if resting {
          return self.met_at(hits, lo)
        }
        return self.close(from, there, hits)
      }
      let k = if rest_at == Some(lo) {
        first
      } else {
        fmin(fmax((0.5 * (lo + b) * grid).round(), first), last)
      }
      next = Some(k / grid)
    }
    if checked >= budget {
      raise too_much(
        if budget < MOST_SAMPLES {
          "motion exceeds contact sweep transform budget; simplify the contact set or use smaller increments"
        } else {
          "motion exceeds contact sweep sampling budget; drive the joint in smaller increments"
        },
      )
    }
    let mut hi = 1.0
    let mut there = at
    if next is Some(t) {
      hi = t
      there = look(t)
    } else {
      hi = lo + fmax(ahead, finest)
      if hi >= 1.0 - 1.0e-9 * finest {
        hi = 1.0
      }
      // A stretch longer than the even spacing is judged through its middle too.
      let mut share = 0.0
      while true {
        let spacings = (hi - lo) / finest
        if hi - lo <= finest * (1.0 + 1.0e-9) {
          there = look(hi)
          share = self.share([at, there], spacings)
          break
        }
        let middle = look(0.5 * (lo + hi))
        there = look(hi)
        if !one_way(at.1, middle.1, there.1) {
          hi = fmax(0.5 * (lo + hi), lo + finest)
          turned_back = true
          continue
        }
        share = self.share([at, middle, there], spacings)
        if share > 1.0 {
          hi = lo + fmax((hi - lo) * fmin(0.9 / share, 0.5), finest)
          continue
        }
        break
      }
      let grow = if share > 0.0 { fmin(0.9 / share, 2.0) } else { 2.0 }
      ahead = (hi - lo) * (if turned_back { fmin(grow, 1.0) } else { grow })
      turned_back = false
    }
    checked += 1
    let hits = self.hits(there.0, clear~)
    if !hits.is_empty() {
      rest_known = bad is None && self.at_rest(at.0, there.0, hits)
      if rest_known {
        rest_at = Some(lo)
      }
      bad = Some((hi, hits))
      continue
    }
    lo = hi
    at = there
  }
  None
}

///|
fn Contact::met_at(
  self : Contact,
  hits : Array[Hit],
  t : Double,
) -> @joints.Touch? {
  let mut early = 0.0
  for hit in hits {
    if hit.met is None {
      let off = self.geometry.solid(hit.pair.a).chord +
        self.geometry.solid(hit.pair.b).chord
      early = fmax(early, off)
    }
  }
  let pair = hits[0].pair
  Some({ a: pair.ma.name, b: pair.mb.name, fraction: t, early, })
}

///|
/// The least gap between the bodies of `hits` where they are clear: of flat parts between the
/// layers that were found in each other, else their distance. With `kept`, for moves that keep the
/// levels flat parts share.
fn Contact::gap(
  self : Contact,
  frames : Array[@joints.Mat],
  hits : Array[Hit],
  kept : Bool,
) -> Double raise @joints.JointError {
  let mut gap = @double.infinity
  for hit in hits {
    let pair = hit.pair
    if hit.met is Some(met) &&
      self.flats(pair, frames) is Some(two) &&
      two.gap(met, kept) is Some(mm) {
      gap = fmin(gap, mm)
      continue
    }
    let (a, b) = (self.geometry.bodies[pair.a], self.geometry.bodies[pair.b])
    let (mm, off) = (self.geometry.scene.apart)(
      a.solid,
      frames[pair.a],
      b.solid,
      frames[pair.b],
    ) catch {
      NotCovered(why) | Invalid(why) =>
        raise @joints.JointError::NotCovered(
          "how far \{pair.ma.name} and \{pair.mb.name} are apart (\{why})",
        )
      e => raise e
    }
    gap = fmin(gap, fmax(mm - off, 0.0))
  }
  gap
}

///|
/// How far from their contact parts come to rest, and how near that is near enough. Flat parts are
/// measured exactly, so they rest just out of touch, where the next drive finds them clear.
fn Contact::rest_band(self : Contact, hits : Array[Hit]) -> (Double, Double) {
  if hits.all(h => h.met is Some(_)) {
    (1.5 * self.touch, 0.5 * self.touch)
  } else {
    (0.0, 1.0e-9 * self.scale)
  }
}

///|
/// Whether `hits` are as near their contact as closing in toward `to` brings them.
fn Contact::at_rest(
  self : Contact,
  frames : Array[@joints.Mat],
  to : Array[@joints.Mat],
  hits : Array[Hit],
) -> Bool raise @joints.JointError {
  let (off, near) = self.rest_band(hits)
  self.gap(frames, hits, self.keeps_levels(frames, to, hits)) - off <= near
}

///|
/// Whether the flat parts of `hits` whose gap is taken between the levels they share stand between the
/// same ones where `to` has them.
fn Contact::keeps_levels(
  self : Contact,
  from : Array[@joints.Mat],
  to : Array[@joints.Mat],
  hits : Array[Hit],
) -> Bool {
  hits.all(hit => {
    guard hit.met is Some(_) &&
      self.flats(hit.pair, from) is Some(here) &&
      here.is_narrowed() else {
      return true
    }
    self.flats(hit.pair, to) is Some(there) && here.keeps_levels(there)
  })
}

///|
/// Where parts clear at `lo` and in each other at `hi` first touch. From a clear place, a move in
/// which no point goes further than the gap stays clear.
fn Contact::close(
  self : Contact,
  lo : Stand,
  hi : Stand,
  hits : Array[Hit],
) -> @joints.Touch? raise @joints.JointError {
  let watched = hits.filter(h => h.met is Some(_)).map(h => h.pair)
  let mut lo = lo
  let mut hi = hi
  let mut hits = hits
  while true {
    let rest = self.close_in(lo, hi, hits)
    if rest.t <= lo.t || watched.is_empty() {
      return self.met_at(hits, rest.t)
    }
    // Of flat parts only the layers that met are measured: others may have met before.
    match self.met_before(lo, rest, watched, hits) {
      None => return self.met_at(hits, rest.t)
      Some((a, b, met)) => {
        lo = a
        hi = b
        hits = met
      }
    }
  }
  None
}

///|
fn Contact::close_in(
  self : Contact,
  from : Stand,
  hi : Stand,
  hits : Array[Hit],
) -> Stand raise @joints.JointError {
  let (off, near) = self.rest_band(hits)
  let travel = (a : Stand, b : Stand) => {
    let mut far = 0.0
    for h in hits {
      far = fmax(far, self.travel(h.pair, a.frames, b.frames))
    }
    far
  }
  let mut at = from
  while self.advances > 0 {
    self.advances -= 1
    // A gap between the levels flat parts share holds for a step where both its ends keep them.
    let mut kept = self.keeps_levels(at.frames, hi.frames, hits)
    let mut gap = self.gap(at.frames, hits, kept) - off
    if gap <= near {
      break
    }
    // The furthest step whose move stays within the gap: guessed from the move to `hi`, then halved
    // until it does.
    let whole = travel(at, hi)
    let mut step = if whole > 0.0 {
      (hi.t - at.t) * fmin(0.5 * gap / whole, 1.0)
    } else {
      hi.t - at.t
    }
    let mut next = None
    for _ in 0..<64 {
      let there = self.stand(at.t + step).0
      if kept && !self.keeps_levels(at.frames, there.frames, hits) {
        kept = false
        gap = self.gap(at.frames, hits, false) - off
        if gap <= near {
          break
        }
      }
      if travel(at, there) < gap {
        next = Some(there)
        break
      }
      step *= 0.5
    }
    guard next is Some(there) && there.t > at.t else { break }
    at = there
  }
  at
}

///|
/// Where bodies of `watched` pass into each other between two places, clear at the first: a clear
/// place before that, one where they do, and the pairs.
fn Contact::met_before(
  self : Contact,
  from : Stand,
  to : Stand,
  watched : Array[Pair],
  hits : Array[Hit],
) -> (Stand, Stand, Array[Hit])? raise @joints.JointError {
  let met = self.hits(to.frames, among=watched)
  if !met.is_empty() {
    return Some((from, to, met))
  }
  let clear = (a : Stand, b : Stand) => {
    watched.all(pair => {
      guard self.flats(pair, a.frames) is Some(x) &&
        self.flats(pair, b.frames) is Some(y) else {
        return true
      }
      let mut met = @flats.Met::nothing()
      for h in hits {
        if h.pair.a == pair.a && h.pair.b == pair.b && h.met is Some(m) {
          met = m
        }
      }
      x.apart_until(y, met, self.travel(pair, a.frames, b.frames))
    })
  }
  // The stretches not known clear, in order along the way.
  let open : Array[(Stand, Stand)] = []
  if !clear(from, to) {
    open.push((from, to))
  }
  while !open.is_empty() && self.looks > 0 {
    self.looks -= 1
    let mut widest = 0
    for i, s in open {
      if s.1.t - s.0.t > open[widest].1.t - open[widest].0.t {
        widest = i
      }
    }
    let first = open[0].0
    let (a, b) = open.remove(widest)
    let middle = self.stand(0.5 * (a.t + b.t)).0
    let met = self.hits(middle.frames, among=watched)
    if !met.is_empty() {
      return Some((first, middle, met))
    }
    let mut at = widest
    for half in [(a, middle), (middle, b)] {
      if !clear(half.0, half.1) {
        open.insert(at, half)
        at += 1
      }
    }
  }
  None
}
