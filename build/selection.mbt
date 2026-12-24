// Finding the profiles a feature takes in the sketch as it is now. Ported from
// `crates/doc/src/profile_refs.rs` (all but saving a pick, `capture_…`), and
// `select_profiles` and `curve_pick_error` of `crates/doc/src/eval.rs`.

///|
const MAX_SELECTIONS : Int32 = 128

///|
const MAX_SIDED_PROFILES : Int32 = 1024

///|
const MAX_SIDED_LOOP_CURVES : Int32 = 512

///|
const MAX_SIDED_CURVES : Int32 = 65536

///|
const MAX_MODEL_WHOLE_HOLES : Int32 = 1024

///|
const WHOLE_MAX_ID_BYTES : Int32 = 512

///|
const MAX_WHOLE_LOOP_CURVES : Int32 = @sketch.CEILING_POINTS

///|
const MAX_WHOLE_CURVES : Int32 = 2 * @sketch.CEILING_POINTS

///|
/// The most curves a link may make (`MAX_LINK_ENTITIES`).
const MAX_LINK_ENTITIES : Int32 = 20000

///|
/// Curves of a loop, and profiles of a sketch, that a lost pick is still looked for in.
const MAX_FALLBACK_CURVES : Int32 = 512

///|
const MAX_FALLBACK_PROFILES : Int32 = 10000

///|
const TOO_MANY_CURVES : String = "the picked profiles have too many curves to keep track of; pick fewer profiles at once, or draw their outlines with fewer curves"

///|
const ISLANDS : String = "islands inside it stay holes"

///|
/// The error for a profile picked by curves that no longer names exactly one.
fn curve_pick_error(
  e : @regions.CurvePick,
  ids : Array[String],
  sketch : String,
) -> Failure {
  match e {
    Missing =>
      Invalid(
        "no profile of \{sketch} is bounded by exactly the curves \{listed(ids)} (a curve was deleted, or another curve now cuts the region)",
      )
    Ambiguous(n) =>
      Invalid(
        "\{n} profiles of \{sketch} are bounded by exactly the curves \{listed(ids)}; add a curve that tells them apart, or pick by index or point",
      )
  }
}

///|
/// The regions a feature takes, with what it says of picks it had to look for.
fn select_profiles(
  ss : Solved,
  pick : Pick,
  notes : Array[String],
) -> Array[@values.Region2] raise Failure {
  let ps = ss.profiles
  if ps.is_empty() {
    raise no_closed_profiles(ss)
  }
  let out = match pick {
    All => every_profile(ss).map(p => p.region)
    DrawnMaterial =>
      match drawn_material(ss) {
        None => every_profile(ss).map(p => p.region)
        Some(material) => material.map(p => p.region)
      }
    Indices(indices) => {
      let seen = Set([])
      let out = []
      for i in indices {
        if !insert_new(seen, i) {
          continue
        }
        guard i < ps.length().to_uint64() else {
          raise Unknown("profile \{i} of \{ss.name}")
        }
        out.push(ps[i.to_int()].region)
      }
      out
    }
    Points(points) => {
      let taken = []
      for p in points {
        guard @regions.profile_at_point(ps, p) is Some(i) else {
          raise Unknown(
            "profile at [\{debug_number(p.x)}, \{debug_number(p.y)}] in \{ss.name}",
          )
        }
        if !taken.contains(i) {
          taken.push(i)
        }
      }
      taken.map(i => ps[i].region)
    }
    _ => {
      let exact = Some(selection_indices(ss, pick, None)) catch { _ => None }
      let indices = match exact {
        Some(indices) => indices
        None => {
          let said = []
          let indices = selection_indices(ss, pick, Some(said))
          if pick is (Curves(_, _) | SidedCurves(_) | Mixed(_)) {
            notes.append(said)
          }
          indices
        }
      }
      indices.map(i => ps[i].region)
    }
  }
  if out.is_empty() {
    raise Invalid("no profile selected")
  }
  out
}

///|
/// Rust's `{x:?}` for a number.
fn debug_number(x : Double) -> String {
  let s = shown(x)
  if x.is_nan() || x.is_inf() || s.contains(".") {
    s
  } else {
    s + ".0"
  }
}

///|
/// Add `x`; whether it was not there yet.
fn[T : Hash + Eq] insert_new(set : Set[T], x : T) -> Bool {
  if set.contains(x) {
    false
  } else {
    set.insert(x)
    true
  }
}

///|
/// What "every profile" takes: what was drawn, and projected reference geometry only
/// where the drawn curves make no profile; letters keep their counters.
fn every_profile(ss : Solved) -> Array[@regions.Profile] {
  let drawn = @regions.find_drawn_profiles(ss.sketch)
  @regions.without_text_counters(
    ss.sketch,
    if drawn.is_empty() {
      ss.profiles
    } else {
      drawn
    },
  )
}

///|
/// What a feature made without picking takes: the drawn profiles inside an even number of
/// others' holes, less the gaps crossing loops close off. `None` where that is every
/// profile.
fn drawn_material(ss : Solved) -> Array[@regions.Profile]? {
  let drawn_only = @regions.drawn_sketch(ss.sketch)
  let drawn = @regions.find_profiles(drawn_only.unwrap_or(ss.sketch))
  let (ps, searched) = if drawn.is_empty() {
    (ss.profiles, ss.sketch)
  } else {
    (drawn, drawn_only.unwrap_or(ss.sketch))
  }
  let gaps = @regions.every_enclosed_gap(searched, ps)
  if ps.all(p => p.region.holes.is_empty()) && !gaps.any(g => g) {
    return None
  }
  let material = material_profiles(ps, gaps)
  let all = @regions.without_text_counters(ss.sketch, ps)
  if material.map(p => p.outer_curves) == all.map(p => p.outer_curves) {
    return None
  }
  Some(material)
}

///|
/// The profiles of `ss` whose inside lies in one of `regions`.
fn profiles_inside(
  ss : Solved,
  regions : Array[@regions.Profile],
) -> Array[Int32] {
  let out = []
  for i, p in ss.profiles {
    let probe = p.region.interior_point()
    if regions.any(d => d.contains(probe)) {
      out.push(i)
    }
  }
  out
}

///|
/// The profiles that are material: inside an even number of the others' holes, and not a
/// gap.
fn material_profiles(
  ps : Array[@regions.Profile],
  gaps : Array[Bool],
) -> Array[@regions.Profile] {
  let holes = []
  for p in ps {
    if !p.region.holes.is_empty() {
      holes.push(
        p.region.holes.map(hole => {
          let ring = hole.polyline(1.0e-3)
          (ring, ring.bounds())
        }),
      )
    }
  }
  let out = []
  for i, p in ps {
    if gaps.get(i).unwrap_or(false) {
      continue
    }
    let probe = p.region.interior_point()
    let mut around = 0
    for of in holes {
      if of.any(h => h.1.contains(probe) && h.0.contains(probe)) {
        around += 1
      }
    }
    if around % 2 == 0 {
      out.push(p)
    }
  }
  out
}

///|
/// What an extrude that takes every profile says of a loop that crosses itself, and so
/// bounds several of them.
fn crossing_loop_notes(
  ss : Solved,
  pick : Pick,
  feature : String,
  verb : String,
) -> Array[String] {
  let every = match pick {
    All => true
    DrawnMaterial => drawn_material(ss) is None
    _ => false
  }
  if !every {
    return []
  }
  let taken = every_profile(ss)
  if taken.length() < 2 {
    return []
  }
  let out = []
  for l in @regions.crossing_loops(ss.sketch) {
    let mut regions = 0
    for p in taken {
      if !p.outer_curves.is_empty() &&
        p.outer_curves.all(c => l.curves.contains(c)) {
        regions += 1
      }
    }
    if regions > 1 {
      let pairs = l.crossings.map(c => "`\{c.0}` and `\{c.1}`").join(", ")
      out.push(
        "the outline of `\{ss.name}` crosses itself (\{pairs} cross), so it bounds \{regions} regions and `\{feature}` \{verb} each of them",
      )
    }
  }
  out
}

///|
fn validate_whole(profiles : Array[Boundary]) -> Unit raise Failure {
  if profiles.is_empty() || profiles.length() > MAX_SELECTIONS {
    raise Invalid(
      "whole-source profile selection needs bounded unique profiles",
    )
  }
  let mut total = 0
  for i, profile in profiles {
    if profile.holes.length() > MAX_MODEL_WHOLE_HOLES {
      raise Invalid("whole-source profile exceeds 1024 holes")
    }
    for before in profiles[:i] {
      if before == profile {
        raise Invalid("whole-source profile has a duplicate identity")
      }
    }
    // Holes may share a curve; no hole shares the outer loop's.
    let not_canonical : Failure = Invalid(
      "whole-source boundary needs canonical disjoint curve identities",
    )
    let outer = Set::from_array(profile.outer)
    for hole, boundary in [profile.outer, ..profile.holes] {
      if boundary.is_empty() {
        raise not_canonical
      }
      if boundary.length() > MAX_WHOLE_LOOP_CURVES {
        raise Invalid(TOO_MANY_CURVES)
      }
      // At most 128 profiles of 1025 loops of 200 000 curves: counted only up to the
      // limit.
      total += boundary.length()
      if total > MAX_WHOLE_CURVES {
        raise Invalid(TOO_MANY_CURVES)
      }
      let mut previous = None
      for curve in boundary {
        if curve.is_empty() ||
          @utf8.encode(curve).length() > WHOLE_MAX_ID_BYTES ||
          curve.iter().any(c => c < ' ' || (c >= '\u{7f}' && c <= '\u{9f}')) ||
          (previous is Some(p) && str_cmp(p, curve) >= 0) ||
          (hole > 0 && outer.contains(curve)) {
          raise not_canonical
        }
        previous = Some(curve)
      }
    }
    for k in 1..<profile.holes.length() {
      if ids_cmp(profile.holes[k - 1], profile.holes[k]) >= 0 {
        raise Invalid("whole-source holes need canonical unique identities")
      }
    }
  }
}

///|
/// The profiles whose whole boundaries are exactly `profiles`.
fn whole_profile_indices(
  ss : Solved,
  profiles : Array[Boundary],
) -> Array[Int32] raise Failure {
  validate_whole(profiles)
  let current = ss.profiles.map(p => p.whole_curve_boundaries())
  profiles.map(identity => {
    let mut found = None
    for i, candidate in current {
      if candidate is Some((outer, holes)) &&
        outer == identity.outer &&
        holes == identity.holes {
        if found is Some(_) {
          raise Failure::Invalid(
            "ambiguous complete source profile in \{ss.name}",
          )
        }
        found = Some(i)
      }
    }
    match found {
      Some(i) => i
      None => raise Failure::Unknown("complete source profile in \{ss.name}")
    }
  })
}

///|
fn same_ids(a : Array[String], b : Array[String]) -> Bool {
  a.length() == b.length() && sorted(a) == sorted(b)
}

///|
/// The profile a saved outline of a whole projected body stands for now; `None` when
/// `curves` is no such outline.
fn projected_boundary(
  ss : Solved,
  curves : Array[String],
) -> Int32? raise Failure {
  let links = ss.links.filter(l => {
    !l.profile_boundary.is_empty() && same_ids(curves, l.profile_boundary)
  })
  guard links is [link, .. others] else { return None }
  let missing = curve_pick_error(Missing, curves, ss.name)
  if !others.is_empty() ||
    link.lost ||
    link.kind != "project" ||
    link.source != "body" {
    raise missing
  }
  let output = []
  for c in ss.sketch.curves {
    if c.link == Some(link.id) {
      output.push(c.id)
    }
  }
  if output.is_empty() || output.length() > MAX_LINK_ENTITIES || ss.incomplete {
    raise missing
  }
  let found = []
  for p in ss.profiles {
    if p.whole_curve_boundaries() is Some((outer, [])) &&
      same_ids(outer, output) {
      found.push(outer)
    }
  }
  guard found is [boundary] else { raise missing }
  Some(@regions.profile_by_curves(ss.profiles, boundary)) catch {
    e => raise curve_pick_error(e, curves, ss.name)
  }
}

///|
fn unique_profile(ss : Solved, curves : Array[String]) -> Int32 raise Failure {
  let mut found = None
  for i, p in ss.profiles {
    if same_ids(curves, p.outer_curves) {
      if found is Some(_) {
        raise Invalid("ambiguous profile boundary in \{ss.name}")
      }
      found = Some(i)
    }
  }
  guard found is Some(i) else {
    raise Unknown("profile bounded by \{listed(curves)} in \{ss.name}")
  }
  i
}

///|
/// The curves each offset of the sketch keeps for its outline, sorted, and the offset's
/// id.
fn reserved_boundaries(
  ss : Solved,
) -> Array[(Array[String], String)] raise Failure {
  let found : Array[(Array[String], String)] = []
  for offset in ss.sketch.offsets {
    guard offset.topology is Some(topology) else { continue }
    let reserved = sorted(topology.roles.map(role => role.output))
    if found.any(f => f.0 == reserved) {
      raise Invalid("profile role set belongs to multiple offset associations")
    }
    found.push((reserved, topology.id))
  }
  found
}

///|
fn offset_profile(ss : Solved, id : String) -> Int32 raise Failure {
  let boundary = ss.sketch.offset_boundary(id) catch {
    Invalid(why) => raise Failure::Invalid(why)
    Unknown(what) => raise Failure::Unknown(what)
    _ => raise Failure::Invalid("the offset `\{id}` has no whole boundary")
  }
  unique_profile(ss, boundary)
}

///|
/// A line, an arc or a circle that no free-form offset made.
fn is_analytic(sketch : @sketch.Sketch, id : String) -> Bool {
  sketch.curves.any(c => {
    c.id == id && c.kind is (Line(..) | Arc(..) | Circle(..))
  }) &&
  !sketch.is_freeform_offset_output(id)
}

///|
fn is_analytic_loop(sketch : @sketch.Sketch, curves : Array[String]) -> Bool {
  !curves.is_empty() && curves.all(id => is_analytic(sketch, id))
}

///|
fn is_offset_output(sketch : @sketch.Sketch, id : String) -> Bool {
  sketch.is_freeform_offset_output(id) ||
  sketch.offsets.any(o => o.owns_output(id))
}

///|
fn quoted(ids : Array[String]) -> String {
  ids.map(id => "`\{id}`").join(", ")
}

///|
/// The profiles that best stand for a curve loop that bounds none exactly any more, with
/// what changed: the pieces of the region the loop's curves alone still bound, else the
/// one profile that shares the most of its curves.
fn fallback_loop(
  ss : Solved,
  curves : Array[String],
) -> (Array[Int32], String)? {
  let sketch = ss.sketch
  let analytic_loop = is_analytic_loop(sketch, curves)
  let curves = if analytic_loop {
    @regions.distinct_curves(curves)
  } else {
    curves
  }
  let stored = Set::from_array(curves)
  if stored.is_empty() ||
    stored.length() != curves.length() ||
    curves.length() > MAX_FALLBACK_CURVES ||
    ss.profiles.length() > MAX_FALLBACK_PROFILES {
    return None
  }
  if curves.any(id => sketch.is_freeform_offset_output(id)) {
    return None
  }
  let from_offset = curves.any(id => is_offset_output(sketch, id))
  if from_offset && !analytic_loop {
    return None
  }
  // 1. The loop alone still closes: the pieces of the region it bounds.
  if curves.all(id => ss.is_drawn(id)) {
    let loops = @regions.find_profiles(
      alone_sketch(sketch, id => stored.contains(id)),
    )
    let index = Some(@regions.profile_by_curves(loops, curves)) catch {
      _ => None
    }
    if index is Some(index) && loops.get(index) is Some(whole) {
      let pieces = joined_pieces(
        ss,
        p => whole.region.outer.contains(p.region.interior_point()),
        id => stored.contains(id),
      )
      if !pieces.is_empty() {
        return Some(
          (
            pieces,
            "the profile of \{ss.name} bounded by \{quoted(curves)} is cut by another curve now; using the \{pieces.length()} pieces inside it (\{ISLANDS})",
          ),
        )
      }
    }
  }
  if from_offset {
    return None
  }
  // 2. The closest loop by the curves it shares.
  let counts = ss.profiles.map(p => {
    let mut inside = 0
    let mut outside = 0
    for id in Set::from_array(p.outer_curves) {
      if stored.contains(id) {
        inside += 1
      } else {
        outside += 1
      }
    }
    (inside, outside)
  })
  let mut best = 0
  for c in counts {
    if c.0 > best {
      best = c.0
    }
  }
  if best == 0 || best * 2 < stored.length() {
    return None
  }
  guard only_fewest(counts.mapi((i, c) => (i, c.0, c.1)), best) is Some(index) else {
    return None
  }
  let profile = ss.profiles[index]
  let now = Set::from_array(profile.outer_curves)
  let gone = curves.filter(id => !now.contains(id))
  let new = @regions.distinct_curves(profile.outer_curves).filter(id => {
    !stored.contains(id)
  })
  let changes = []
  if !gone.is_empty() {
    changes.push("\{quoted(gone)} no longer on it")
  }
  if !new.is_empty() {
    changes.push("\{quoted(new)} new")
  }
  Some(
    (
      [index],
      "no profile of \{ss.name} is bounded by exactly \{quoted(curves)} any more (\{changes.join(", ")}); using the profile that shares \{best} of its \{curves.length()} curves",
    ),
  )
}

///|
/// Of the profiles (index, curves shared, curves not) that share `best`, the one with the
/// fewest others; `None` for a tie.
fn only_fewest(scored : Array[(Int32, Int32, Int32)], best : Int32) -> Int32? {
  let mut found = None
  let mut fewest = 0
  let mut tied = false
  for s in scored {
    let (i, shared, new) = s
    if shared != best {
      continue
    }
    if found is None || new < fewest {
      found = Some(i)
      fewest = new
      tied = false
    } else if new == fewest {
      tied = true
    }
  }
  if tied {
    None
  } else {
    found
  }
}

///|
/// The curves of a loop as runs: consecutive pieces of one curve count once.
fn curve_runs(ids : Array[String]) -> Array[String] {
  let runs = []
  for id in ids {
    if !(runs is [.., last] && last == id) {
      runs.push(id)
    }
  }
  while runs.length() > 1 && runs is [first, .., last] && first == last {
    runs.pop() |> ignore
  }
  runs
}

///|
/// The profile a loop of free curves names when only how many pieces a curve has along it
/// changed.
fn same_curve_runs(ss : Solved, curves : Array[String]) -> Int32? {
  if curves.length() > MAX_FALLBACK_CURVES ||
    ss.profiles.length() > MAX_FALLBACK_PROFILES {
    return None
  }
  let saved = curve_runs(curves)
  let n = saved.length()
  if n < 3 || n != count_distinct(curves) || n == curves.length() {
    return None
  }
  let mut found = None
  for i, p in ss.profiles {
    let runs = curve_runs(p.outer_curves)
    if runs.length() == n &&
      runs.search(saved[0]) is Some(k) &&
      Array::makei(n, j => runs[(k + j) % n]) == saved {
      if found is Some(_) {
        return None
      }
      found = Some(i)
    }
  }
  found
}

///|
fn counted(ids : Array[String]) -> Map[String, Int32] {
  let counts = Map([])
  for id in ids {
    counts[id] = counts.get(id).unwrap_or(0) + 1
  }
  counts
}

///|
/// The profile a loop of free curves stands for when some of them, one piece each, left
/// it as hairlines the search no longer goes through.
fn without_hairline_spans(
  ss : Solved,
  curves : Array[String],
) -> (Int32, String)? {
  if curves.length() > MAX_FALLBACK_CURVES ||
    ss.profiles.length() > MAX_FALLBACK_PROFILES {
    return None
  }
  let saved = counted(curves)
  let sketch = ss.sketch
  let hairline = (id, profile : @regions.Profile) => {
    guard ss.is_drawn(id) && ss.curve(id) is Some(curve) else { return false }
    let on_loop = (p : @values.Vec2) => {
      profile.region.outer.segs.any(s => {
        s.point_at(s.closest_param(p)).dist(p) <= @regions.ENDPOINT_JOIN_TOL
      })
    }
    saved.get(id) is Some(1) &&
    !is_analytic(sketch, id) &&
    !is_offset_output(sketch, id) &&
    curve.kind.ends() is Some((a, b)) &&
    [a, b].any(i => sketch.point(i) is Some(p) && on_loop(p))
  }
  let mut found = None
  for i, p in ss.profiles {
    if p.outer_curves.length() >= curves.length() {
      continue
    }
    let now = counted(p.outer_curves)
    if now.iter().any(e => saved.get(e.0) != Some(e.1)) {
      continue
    }
    let gone = sorted(saved.keys().to_array()).filter(id => !now.contains(id))
    if !gone.is_empty() &&
      gone.length() < saved.length() &&
      gone.all(id => hairline(id, p)) {
      if found is Some(_) {
        return None
      }
      found = Some((i, gone))
    }
  }
  guard found is Some((index, gone)) else { return None }
  Some(
    (
      index,
      "no profile of \{ss.name} is bounded by exactly \{quoted(@regions.distinct_curves(curves))} any more (\{quoted(gone)} no longer on it, a hairline piece the profile search now leaves out); using the profile with the rest of its curves",
    ),
  )
}

///|
/// The profiles a pick names, by index. With `notes`, as a feature is evaluated: a loop
/// that bounds nothing exactly any more takes the profiles that stand for it, and `notes`
/// gets what changed; one whose curves are all gone is left out, unless all are.
fn selection_indices(
  ss : Solved,
  pick : Pick,
  notes : Array[String]?,
) -> Array[Int32] raise Failure {
  let gone = []
  let indices = selection_indices_in(ss, pick, notes, gone)
  if indices.is_empty() && gone is [first, ..] {
    raise first
  }
  indices
}

///|
fn add_new(indices : Array[Int32], more : Array[Int32]) -> Unit {
  for i in more {
    if !indices.contains(i) {
      indices.push(i)
    }
  }
}

///|
fn selection_indices_in(
  ss : Solved,
  pick : Pick,
  notes : Array[String]?,
  gone : Array[Failure],
) -> Array[Int32] raise Failure {
  let indices = match pick {
    All => Array::makei(ss.profiles.length(), i => i)
    Indices(indices) =>
      indices.map(i => {
        if i < ss.profiles.length().to_uint64() {
          i.to_int()
        } else {
          -1
        }
      })
    DrawnMaterial =>
      match drawn_material(ss) {
        None => profiles_inside(ss, every_profile(ss))
        Some(material) => profiles_inside(ss, material)
      }
    Curves(loops, sides) => {
      if !sides.is_empty() {
        validate_sided_size(sides)
        if loops.length() != sides.length() {
          raise Invalid("a curve selection needs one side list per loop")
        }
      }
      let boundaries = reserved_boundaries(ss)
      let indices = []
      for k, curves in loops {
        if projected_boundary(ss, curves) is Some(index) {
          indices.push(index)
          continue
        }
        let key = sorted(curves)
        if boundaries.search_by(b => b.0 == key) is Some(at) {
          if curves.length() > 512 || count_distinct(curves) != curves.length() {
            raise Invalid(
              "offset profile has repeated or excessive curve roles",
            )
          }
          indices.push(offset_profile(ss, boundaries[at].1))
          continue
        }
        let saved = saved_sides(loops, sides, k)
        match curve_loop(ss, curves, saved, notes, gone) {
          Exact(index) => indices.push(index)
          Found(found) => add_new(indices, found)
        }
      }
      indices
    }
    OffsetBoundaries(associations) => {
      if associations.is_empty() ||
        associations.length() > MAX_SELECTIONS ||
        count_distinct(associations) != associations.length() {
        raise Invalid(
          "offset profile selection needs unique bounded association identities",
        )
      }
      associations.map(id => offset_profile(ss, id))
    }
    WholeBoundaries(profiles) => whole_profile_indices(ss, profiles)
    TextRegions(links) => text_region_indices(ss, links)
    SidedCurves(loops) => sided_indices(ss, loops, notes)
    LinkedFaces(links) => linked_face_indices(ss, links)
    Mixed(picks) => {
      if picks.is_empty() || picks.length() > MAX_SELECTIONS {
        raise Invalid(
          "a mixed profile selection needs a bounded, non-empty list of picks",
        )
      }
      let indices = []
      for pick in picks {
        if pick is Mixed(_) {
          raise Invalid("a mixed profile selection cannot hold another")
        }
        if pick is DrawnMaterial {
          raise Invalid(
            "a mixed profile selection cannot hold the default pick (`drawn_material`)",
          )
        }
        add_new(indices, selection_indices_in(ss, pick, notes, gone))
      }
      indices
    }
    Points(points) =>
      points.map(p => {
        let mut found = None
        for i, profile in ss.profiles {
          if profile.contains(p) &&
            !(found is Some(j) &&
            total_cmp(ss.profiles[j].area, profile.area) <= 0) {
            found = Some(i)
          }
        }
        guard found is Some(i) else {
          raise Failure::Unknown(
            "profile at [\{debug_number(p.x)}, \{debug_number(p.y)}] in \{ss.name}",
          )
        }
        i
      })
  }
  if indices.any(i => i < 0 || i >= ss.profiles.length()) {
    raise Invalid("out-of-range profile selection in \{ss.name}")
  }
  indices
}

///|
priv enum LoopMatch {
  /// The profile the loop bounds: taken as often as it is picked.
  Exact(Int32)
  /// Those that stand for it: taken once.
  Found(Array[Int32])
}

///|
/// The profiles of an ordinary curve loop.
fn curve_loop(
  ss : Solved,
  curves : Array[String],
  saved : Array[(String, Side)]?,
  notes : Array[String]?,
  gone : Array[Failure],
) -> LoopMatch raise Failure {
  let by_curves = Ok(@regions.profile_by_curves(ss.profiles, curves)) catch {
    e => Err(e)
  }
  let error = e => curve_pick_error(e, curves, ss.name)
  // Every curve of the loop deleted: leave the loop out and say so.
  if notes is Some(notes) &&
    by_curves is Err(_) &&
    !curves.is_empty() &&
    curves.all(id => !ss.is_drawn(id)) {
    notes.push(
      "no profile of \{ss.name} is bounded by exactly \{quoted(@regions.distinct_curves(curves))} any more (each of those curves deleted or made construction); leaving it out of the feature",
    )
    gone.push(error(Missing))
    return Found([])
  }
  // Repeated ids of free curves name exact pieces; how many pieces a line, an arc or a
  // circle is cut into does not matter.
  if count_distinct(curves) != curves.length() &&
    !is_analytic_loop(ss.sketch, curves) &&
    !ss.profiles.any(p => same_ids(curves, p.outer_curves)) {
    if notes is Some(notes) {
      if same_curve_runs(ss, curves) is Some(index) {
        return Found([index])
      }
      if without_hairline_spans(ss, curves) is Some((index, note)) {
        notes.push(note)
        return Found([index])
      }
    }
    raise error(Missing)
  }
  let e = match by_curves {
    Ok(index) => return Exact(index)
    Err(e) => e
  }
  if e is Ambiguous(_) &&
    saved is Some(sided) &&
    sided_twin(ss, sided) is Some(index) {
    return Found([index])
  }
  guard notes is Some(notes) else { raise error(e) }
  // A curve now cuts the region the saved sides name: its pieces, together.
  let pieces = () => {
    match saved {
      Some(sided) => sided_pieces(ss, Map::from_array(sided))
      None => None
    }
  }
  let fallback = match e {
    Missing =>
      match fallback_loop(ss, curves) {
        None => pieces()
        found => found
      }
    Ambiguous(_) => pieces()
  }
  guard fallback is Some((found, note)) else { raise error(e) }
  notes.push(note)
  Found(found)
}

///|
/// The letters of the texts `links`, in the order of the profiles.
fn text_region_indices(
  ss : Solved,
  links : Array[String],
) -> Array[Int32] raise Failure {
  if links.is_empty() ||
    links.length() > MAX_SELECTIONS ||
    count_distinct(links) != links.length() {
    raise Invalid(
      "a text profile selection needs a bounded list of different texts",
    )
  }
  for id in links {
    guard ss.link(id) is Some(link) && link.kind == "text" && !link.lost else {
      raise Unknown("text \{id} in \{ss.name}")
    }
  }
  let link_of = Map([])
  for curve in ss.sketch.curves {
    if curve.link is Some(link) && links.contains(link) {
      link_of[curve.id] = link
    }
  }
  let counters = @regions.text_counters(ss.sketch, ss.profiles)
  let indices = []
  for i, profile in ss.profiles {
    let owners = profile.outer_curves.map(id => link_of.get(id))
    guard owners.search_by(o => o is Some(_)) is Some(first) else { continue }
    if !owners.all(o => o == owners[first]) {
      raise Invalid(
        "other curves of \{ss.name} now cut into a picked text's letters; pick its profiles again",
      )
    }
    if !counters.get(i).unwrap_or(false) {
      indices.push(i)
    }
  }
  if indices.is_empty() {
    raise Unknown("letters of the picked text in \{ss.name}")
  }
  indices
}

///|
/// The face a projection outlines now, as regions of its curves alone.
fn linked_face_regions(
  ss : Solved,
  id : String,
) -> Array[@regions.Profile] raise Failure {
  guard ss.link(id) is Some(link) &&
    link.kind == "project" &&
    link.source == "face" else {
    raise Unknown("projected face \{id} in \{ss.name}")
  }
  if ss.sketch.curves.length() > MAX_LINK_ENTITIES * 4 {
    raise Invalid(
      "\{ss.name} has too many curves to find the projected face in",
    )
  }
  let alone = ss.sketch.copy()
  let mut own = 0
  for curve in alone.curves {
    curve.construction = curve.link != Some(id)
    if !curve.construction {
      own += 1
    }
  }
  let search = @regions.find_profiles_checked(alone)
  let nothing : Failure = Invalid(
    "the outline of the face \{ss.name} was sketched on makes no profile",
  )
  if own == 0 || search.incomplete {
    raise nothing
  }
  let outer = []
  for k, profile in search.profiles {
    let inside = profile.region.interior_point()
    let mut within = false
    for j, other in search.profiles {
      if j != k && other.region.outer.contains(inside) {
        within = true
        break
      }
    }
    if !within {
      outer.push(profile)
    }
  }
  if outer.is_empty() {
    raise nothing
  }
  outer
}

///|
/// The profiles inside the faces the projections `links` outline.
fn linked_face_indices(
  ss : Solved,
  links : Array[String],
) -> Array[Int32] raise Failure {
  if links.is_empty() ||
    links.length() > MAX_SELECTIONS ||
    count_distinct(links) != links.length() {
    raise Invalid(
      "a face profile selection needs a bounded list of different projected faces",
    )
  }
  let faces = []
  for id in links {
    faces.append(linked_face_regions(ss, id))
  }
  let indices = profiles_inside(ss, faces)
  if indices.is_empty() {
    raise Invalid(
      "no profile of \{ss.name} lies inside the face it was sketched on",
    )
  }
  indices
}

///|
/// How thin a part of an outline is no wall of a body: its area over its length.
const HAIRLINE_LOBE : Double = 1.0e-5

///|
/// Whether an outline of `region` meets itself around a part too thin to build.
fn has_hairline_lobe(region : @values.Region2) -> Bool {
  region
  .loops()
  .any(outline => {
    let segs = outline.segs
    for i in 0..<segs.length() {
      for j in (i + 1)..<segs.length() {
        if segs[i].start().dist(segs[j].start()) > 1.0e-9 {
          continue
        }
        for part in [segs[i:j].to_owned(), [..segs[j:], ..segs[:i]]] {
          let part : @values.Loop2 = { segs: part, }
          let length = part.segs.fold(init=0.0, (sum, s) => {
            sum + s.start().dist(s.end())
          })
          if part.signed_area().abs() < HAIRLINE_LOBE * length {
            return true
          }
        }
      }
    }
    false
  })
}
