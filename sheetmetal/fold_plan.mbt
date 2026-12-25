// What a fold does to its panel: `plan_fold_outline` and `apply_fold` of
// crates/doc/src/sheet_surface_features.rs.

///|
fn least_by(items : Array[Int32], key : (Int32) -> Double) -> Int32? {
  let mut best : (Double, Int32)? = None
  for c in items {
    let k = key(c)
    if best is None || (best is Some((b, _)) && k < b) {
      best = Some((k, c))
    }
  }
  best.map(b => b.1)
}

///|
/// The zone's material between two of its lines, piece by piece: its reach along the line, and
/// its straight edges on the zone's near and far line.
priv struct Chords {
  spans : Array[(Double, Double)]
  near : Array[Array[(Double, Double)]]
  far : Array[Array[(Double, Double)]]
}

///|
/// Whether every chord taken parts the pieces on its two sides, with the chords not taken joining
/// theirs.
fn parted_by(
  taken : Array[Bool],
  sides : Array[(Array[Int32], Array[Int32])],
  count : Int32,
) -> Bool raise SheetError {
  let root = Array::makei(count, i => i)
  let find = (x : Int32) => {
    let mut x = x
    while root.get(x) is Some(up) && up != x {
      x = up
    }
    x
  }
  for c, s in sides {
    if at(taken, c) {
      continue
    }
    let all = [..s.0, ..s.1]
    for k in 1..<all.length() {
      put(root, find(all[0]), find(all[k]))
    }
  }
  for c, s in sides {
    if !at(taken, c) {
      continue
    }
    if s.0.is_empty() || s.1.is_empty() {
      return false
    }
    let below = s.0.map(find)
    if s.1.any(k => below.contains(find(k))) {
      return false
    }
  }
  true
}

///|
/// The sets of `size` of `n` things, in order.
fn sets_of(n : Int32, size : Int32) -> Array[Array[Int32]] {
  let out = []
  let pick = Array::makei(size, i => i)
  while true {
    out.push(pick.copy())
    let mut i = size - 1
    while i >= 0 && pick[i] >= n - size + i {
      i -= 1
    }
    if i < 0 {
      break
    }
    let start = pick[i] + 1
    for k in i..<size {
      pick[k] = start + (k - i)
    }
  }
  out
}

///|
fn Sheet::plan_within(
  self : Sheet,
  f : FoldSetup,
  region : @values.Region2,
  line : (@values.Vec2, @values.Vec2),
  n : @values.Vec2,
  position : String,
  pockets : Array[Footprint],
) -> Planned raise SheetError {
  let rule = self.rule
  let t = rule.thickness
  let i = f.panel
  let here = f.place()
  let bend = f.bend
  let ba = bend.allowance(rule)
  let l = line.0.dot2(n)
  guard zone_start(position, l, n, ba, bend, t, region) is Some(s0) else {
    raise Refused(
      "unknown fold position `\{position}` (centerline, start, end or mould)",
    )
  }
  let u = n.left()
  let tol = fmax(fmax(ba, t) * 1.0e-6, 1.0e-9)
  let side = (q : @values.Vec2) => q.dot2(n) - s0
  if half_of(region, n, s0 + ba).is_empty() {
    raise Refused(FOLD_NOTHING_MOVES)
  }
  // the panel's material: its region less the cuts on it that reach the zone, and those that
  // meet one of these
  let mine = self.cuts.filter(c => c.panel == i).map(c => c.region)
  let took = mine.map(r => {
    let (lo, hi) = extent_of(r, n)
    hi > s0 + tol && lo < s0 + ba - tol
  })
  while true {
    let mut grew = false
    for k, r in mine {
      if took[k] {
        continue
      }
      for j, other in mine {
        if took[j] && !common(r, other).is_empty() {
          took[k] = true
          grew = true
          break
        }
      }
    }
    if !grew {
      break
    }
  }
  let own_cuts = []
  for k, r in mine {
    if took[k] {
      own_cuts.push(r)
    }
  }
  let material = minus([region], own_cuts)
  // 1. The chords: the material between the zone's lines.
  let holes : Array[@values.Region2] = region.holes.map(h => {
    outer: h.ccw(),
    holes: [],
  })
  holes.append(own_cuts)
  let strips = minus(
    band_of({ outer: region.outer, holes: [], }, n, s0, s0 + ba),
    holes,
  ).filter(p => {
    let (lo, hi) = extent_of(p, n)
    hi - lo > tol
  })
  if strips.is_empty() {
    raise Refused("the fold's bend zone runs off its panel")
  }
  let on_tol = fmax(ba * 1.0e-4, tol)
  let ch : Chords = {
    spans: strips.map(p => extent_of(p, u)),
    near: strips.map(p => edges_on([p.outer], n, u, s0, on_tol)),
    far: strips.map(p => edges_on([p.outer], n, u, s0 + ba, on_tol)),
  }
  let count = strips.length()
  let is_chord = Array::makei(count, c => {
    !ch.near[c].is_empty() && !ch.far[c].is_empty()
  })
  if !is_chord.any(x => x) {
    raise Refused(FOLD_ONE_SIDE)
  }
  // 2. The chords the drawn stretch touches.
  let drawn = {
    let (p, q) = (line.0.dot2(u), line.1.dot2(u))
    (fmin(p, q), fmax(p, q))
  }
  let level = if l > s0 + tol && l < s0 + ba - tol { l } else { s0 + ba / 2.0 }
  let edge = if (l - s0).abs() <= tol {
    Some(ch.near)
  } else if (l - s0 - ba).abs() <= tol {
    Some(ch.far)
  } else {
    None
  }
  let on_line : Array[(Double, Double)?] = []
  for c, p in strips {
    if !is_chord[c] {
      on_line.push(None)
      continue
    }
    match edge {
      Some(e) => {
        let mut reach : (Double, Double)? = None
        for x in e[c] {
          reach = match reach {
            None => Some(x)
            Some((lo, hi)) => Some((fmin(lo, x.0), fmax(hi, x.1)))
          }
        }
        on_line.push(reach)
      }
      None => on_line.push(extent_across(p, n.scale(level), u))
    }
  }
  let gap = (c : Int32) => {
    match on_line[c] {
      Some((lo, hi)) => fmax(fmax(lo - drawn.1, drawn.0 - hi), 0.0)
      None => @double.infinity
    }
  }
  let picked = Array::makei(count, c => gap(c) <= tol)
  let every = Array::makei(count, c => c)
  if !picked.contains(true) {
    // drawn wholly inside a cut-out: the chords either side of it
    let mut before : (Double, Int32)? = None
    let mut after : (Double, Int32)? = None
    for c in every {
      guard on_line[c] is Some((lo, hi)) else { continue }
      if hi <= drawn.0 + tol &&
        (before is None || (before is Some((b, _)) && hi >= b)) {
        before = Some((hi, c))
      }
      if lo >= drawn.1 - tol &&
        (after is None || (after is Some((b, _)) && lo < b)) {
        after = Some((lo, c))
      }
    }
    let mid = n.scale(level) + u.scale((drawn.0 + drawn.1) / 2.0)
    if region.outer.holds(mid) &&
      before is Some((_, b)) &&
      after is Some((_, a)) {
      picked[b] = true
      picked[a] = true
    }
  }
  if !picked.contains(true) {
    raise Refused("the fold's line as drawn crosses no material of its panel")
  }
  let way = line.1 - line.0
  let forward = way.dot2(u) >= 0.0
  let along_way = (c : Int32) => {
    if forward {
      ch.spans[c].0
    } else {
      -ch.spans[c].1
    }
  }
  // 3. Each picked chord must part the panel, with as few more chords as it takes.
  let touching = (
    pieces : Array[@values.Region2],
    edges : Array[(Double, Double)],
    level : Double,
  ) => {
    let out : Array[Int32] = []
    for k, g in pieces {
      if stretches_meet(edges, edges_on(all_loops(g), n, u, level, tol), tol) {
        out.push(k)
      }
    }
    out
  }
  let all_cut = minus(material, strips)
  let all_sides = every.map(c => {
    (touching(all_cut, ch.near[c], s0), touching(all_cut, ch.far[c], s0 + ba))
  })
  let parts = (taken : Array[Bool]) => {
    parted_by(taken, all_sides, all_cut.length())
  }
  let mut taken : Array[Bool]? = None
  if parts(picked) {
    taken = Some(picked)
  } else {
    let rest = every.filter(c => is_chord[c] && !picked[c])
    stable_sort(rest, (x, y) => {
      let c = gap(x).compare(gap(y))
      if c != 0 {
        c
      } else {
        along_way(x).compare(along_way(y))
      }
    })
    let with_set = (set : Array[Int32]) => {
      let more = picked.copy()
      for c in set {
        more[c] = true
      }
      more
    }
    if rest.length() <= MOST_CHORDS_TRIED {
      for size in 1..<(rest.length() + 1) {
        let sets = sets_of(rest.length(), size).map(s => s.map(k => rest[k]))
        let reach = (s : Array[Int32]) => {
          s.fold(init=0.0, (sum, c) => sum + gap(c))
        }
        let first = (s : Array[Int32]) => {
          s.fold(init=@double.infinity, (m, c) => fmin(m, along_way(c)))
        }
        stable_sort(sets, (a, b) => {
          let c = reach(a).compare(reach(b))
          if c != 0 {
            c
          } else {
            first(a).compare(first(b))
          }
        })
        for s in sets {
          if parts(with_set(s)) {
            taken = Some(with_set(s))
            break
          }
        }
        if taken is Some(_) {
          break
        }
      }
    } else {
      for k in 1..<(rest.length() + 1) {
        let more = with_set(rest[:k].to_owned())
        if !parts(more) {
          continue
        }
        for x in 0..<k {
          let c = rest[k - 1 - x]
          more[c] = false
          if !parts(more) {
            more[c] = true
          }
        }
        taken = Some(more)
        break
      }
    }
  }
  guard taken is Some(taken) else { raise Refused(FOLD_UNPARTED) }
  // the panel cut along the chords taken and the zone's other material beside or between them
  let taken_spans = []
  for c in every {
    if taken[c] {
      taken_spans.push(ch.spans[c])
    }
  }
  let into_zone = every.map(c => {
    if taken[c] {
      return true
    }
    if is_chord[c] {
      return false
    }
    let s = ch.spans[c]
    taken_spans.any(x => x.0 < s.1 - tol && x.1 > s.0 + tol) ||
    (
      taken_spans.any(x => x.1 <= s.0 + tol) &&
      taken_spans.any(x => x.0 >= s.1 - tol)
    )
  })
  let pieces = if into_zone.all(x => x) {
    all_cut
  } else {
    let cut = []
    for c in every {
      if into_zone[c] {
        cut.push(strips[c])
      }
    }
    minus(material, cut)
  }
  let sides : Array[(Array[Int32], Array[Int32])] = every.map(c => {
    if taken[c] {
      (touching(pieces, ch.near[c], s0), touching(pieces, ch.far[c], s0 + ba))
    } else {
      ([], [])
    }
  })
  for c in every {
    let (below, beyond) = sides[c]
    if taken[c] &&
      (
        below.is_empty() ||
        beyond.is_empty() ||
        below.any(k => beyond.contains(k))
      ) {
      raise Refused(FOLD_UNPARTED)
    }
  }
  let outline = outline_corners(region.outer)
  let corner_error = (of : Array[Int32], cut_outs : Bool) => {
    let folds = (q : @values.Vec2) => {
      of.any(c => {
        let s = ch.spans[c]
        q.dot2(u) >= s.0 - tol && q.dot2(u) <= s.1 + tol
      })
    }
    let all = outline.copy()
    if cut_outs {
      for m in material {
        for l in all_loops(m) {
          all.append(outline_corners(l))
        }
      }
    }
    let corners : Array[(@values.Vec2, Double)] = []
    for c in all {
      let sc = side(c)
      if sc > 1.0e-6 &&
        sc < ba - 1.0e-6 &&
        folds(c) &&
        !corners.any(q => q.0.dist2(c) <= tol) {
        corners.push((c, sc))
      }
    }
    let mid = v2((line.0.x + line.1.x) / 2.0, (line.0.y + line.1.y) / 2.0)
    let mut nearest : @values.Vec2? = None
    for x in corners {
      let closer = match nearest {
        None => true
        Some(y) => {
          let (dx, dy) = (x.0.dist2(mid), y.dist2(mid))
          if (dx - dy).abs() <= tol {
            x.0.dot2(way) < y.dot2(way)
          } else {
            dx < dy
          }
        }
      }
      if closer {
        nearest = Some(x.0)
      }
    }
    guard nearest is Some(c) else { return None }
    let to_fold = corners.fold(init=0.0, (m, x) => fmax(m, x.1))
    let to_stay = corners.fold(init=0.0, (m, x) => fmax(m, ba - x.1))
    let w = placed(here, c, 0.0)
    let of = if outline.any(q => q.dist2(c) <= tol) {
      "the sheet's outline"
    } else {
      "a cut-out"
    }
    if cut_outs {
      let clearance = (to_stay * 1000.0).ceil() / 1000.0
      let (edge, _) = extent_of(region, n)
      let advice = if s0 - clearance > edge + tol {
        "To clear the opening, move the fold line at least \{decimals(clearance, 3)} mm toward the side that stays"
      } else {
        "There is too little room for the bend between the opening and the fixed edge"
      }
      return Some(
        "the bend zone (\{decimals(ba, 3)} mm wide) reaches a corner of \{of} at \{spot(w)}. One bend reaches separate pieces on the moving side. \{advice}",
      )
    }
    Some(
      "the bend zone (\{decimals(ba, 3)} mm wide) reaches a corner of \{of} at \{spot(w)}: move the fold line at least \{decimals(to_fold, 3)} mm toward the side that folds or \{decimals(to_stay, 3)} mm toward the side that stays",
    )
  }
  // 4. The side along `n` folds: each piece freed on it turns on its own bend.
  let kept = []
  let freed = pieces.mapi((k, g) => {
    let from = extent_of(g, n).0
    from >= s0 + ba - tol ||
    (
      from > s0 + tol &&
      sides.any(s => s.1.contains(k)) &&
      !sides.any(s => s.0.contains(k))
    )
  })
  let hangs : Array[Array[Int32]] = pieces.map(_ => [])
  let split = []
  for c in every {
    match sides[c].1 {
      [] => ()
      [k] => if freed[k] { hangs[k].push(c) }
      _ => split.push(c)
    }
  }
  let contact = (c : Int32) => {
    guard on_line[c] is Some((lo, hi)) else { return "" }
    let height = if edge is Some(_) { l } else { level }
    let q = n.scale(height) + u.scale((lo + hi) / 2.0)
    // The planar booleans of the original leave less rounding than these: none may show as the
    // sign of a zero.
    let still = (x : Double) => if x.abs() < 1.0e-12 { 0.0 } else { x }
    let p = placed(here, q, 0.0)
    " at \{spot(@values.vec3(still(p.x), still(p.y), still(p.z)))}"
  }
  if split.get(0) is Some(chord) {
    raise Refused(
      corner_error(split, true).unwrap_or(
        "\{FOLD_ROUND_MATERIAL}. One bend reaches two pieces\{contact(chord)}. Move the fold line clear of the opening.",
      ),
    )
  }
  for k, g in pieces {
    if !freed[k] {
      kept.push(g)
    }
  }
  let stays = match kept {
    [one] => one
    [] => raise Refused("the fold leaves nothing on its fixed side")
    _ => return Cannot(FOLD_FIXED_APART)
  }
  for k, h in hangs {
    if freed[k] && h.is_empty() {
      raise Refused(
        "not supported yet: a piece of the panel past the fold's bend zone that no stretch of the bend holds",
      )
    }
  }
  // the pieces in their order along the line as drawn
  let reach_of = (cs : Array[Int32]) => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for c in cs {
      let s = ch.spans[c]
      let past = curved_ends(strips[c], u, s.0, s.1, tol)
      lo = fmin(lo, s.0 - (if past.0 { CURVE_REACH } else { 0.0 }))
      hi = fmax(hi, s.1 + (if past.1 { CURVE_REACH } else { 0.0 }))
    }
    (lo, hi)
  }
  let order = []
  for k, h in hangs {
    if !h.is_empty() {
      order.push(k)
    }
  }
  let place_of = (k : Int32) => {
    let s = reach_of(hangs[k])
    if forward {
      s.0
    } else {
      -s.1
    }
  }
  stable_sort(order, (x, y) => place_of(x).compare(place_of(y)))
  let first = self.panels.length()
  let moves : Array[FoldPiece] = []
  let bent_chords = []
  let cornered = []
  for k in order {
    let cs = hangs[k]
    let along = cs.copy()
    stable_sort(along, (x, y) => ch.spans[x].0.compare(ch.spans[y].0))
    for x in 1..<along.length() {
      let left = ch.spans[along[x - 1]].1
      let right = ch.spans[along[x]].0
      let between = every.filter(c => {
        let (lo, hi) = ch.spans[c]
        is_chord[c] && !cs.contains(c) && lo < right - tol && hi > left + tol
      })
      if least_by(between, along_way) is Some(chord) {
        raise Refused(
          "\{FOLD_ROUND_MATERIAL}. The bend would cross an intervening strip\{contact(chord)}. Draw the fold across that strip alone, or add a relief cut to separate the pieces.",
        )
      }
    }
    let (lo, hi) = reach_of(cs)
    let (plo, phi) = extent_of(pieces[k], u)
    if !(lo >= drawn.0 - tol && hi <= drawn.1 + tol) {
      cornered.append(cs)
    }
    moves.push({
      region: pieces[k],
      bend: {
        ..bend,
        length: hi - lo,
        near: (0.0, hi - lo),
        far: (0.0, hi - lo),
      },
      start: lo,
      span: (fmin(lo, plo), fmax(hi, phi)),
    })
    bent_chords.append(cs)
  }
  if moves.is_empty() {
    raise Refused(FOLD_NOTHING_MOVES)
  }
  for k, a in moves {
    for b in moves[k + 1:] {
      let hi = fmin(a.start + a.bend.length, b.start + b.bend.length)
      if hi - fmax(a.start, b.start) > tol {
        raise Refused(
          "not supported yet: a fold whose bend zone's pieces lie beside each other along it",
        )
      }
    }
  }
  for c in every {
    if is_chord[c] || !into_zone[c] || taken[c] {
      continue
    }
    let s = ch.spans[c]
    if !moves.any(m => {
        m.start <= s.0 + tol && m.start + m.bend.length >= s.1 - tol
      }) {
      raise Refused(FOLD_ONE_SIDE)
    }
  }
  if corner_error(cornered, false) is Some(why) {
    raise Refused(why)
  }
  // what each zone lacks of its reach is cut from the flat
  let zone_of = (m : FoldPiece) => {
    let (lo, hi) = (m.start, m.start + m.bend.length)
    polygon([
      n.scale(s0) + u.scale(lo),
      n.scale(s0) + u.scale(hi),
      n.scale(s0 + ba) + u.scale(hi),
      n.scale(s0 + ba) + u.scale(lo),
    ])
  }
  let lacking = []
  let mut gaps = false
  for m in moves {
    let (lo, hi) = (m.start, m.start + m.bend.length)
    for g in minus([zone_of(m)], [region]) {
      let (glo, ghi) = extent_of(g, u)
      let gap = glo > lo + tol && ghi < hi - tol
      gaps = gaps || gap
      lacking.push((g, gap))
    }
  }
  let others = []
  if !lacking.is_empty() {
    let flat = self.settle().0.flat()
    let back = at(flat.places, i).inverse()
    for p, r in flat.panels {
      if p != i {
        others.push(carried(back, r))
      }
    }
    for z in flat.zones {
      others.push(carried(back, z.region))
    }
  }
  if gaps {
    for g in lacking {
      if g.1 && others.any(o => !common(g.0, o).is_empty()) {
        raise Refused(FOLD_ZONE_OVER_FLAT_PANEL)
      }
    }
  }
  let cuts = []
  for g in lacking {
    if g.1 {
      cuts.push(g.0)
    } else {
      cuts.append(minus([g.0], others))
    }
  }
  // what lay on the moving side goes with it
  let piece_at = (q : @values.Vec2) => {
    let nudge = fmax(tol * 10.0, 1.0e-6)
    let steps = [-1.0, 0.0, 1.0]
    let holds = (r : @values.Region2) => {
      steps.any(a => {
        steps.any(b => r.holds(q + (n.scale(a) + u.scale(b)).scale(nudge)))
      })
    }
    for k, m in moves {
      if holds(m.region) {
        return Some(first + k)
      }
    }
    if holds(stays) {
      return None
    }
    let reach = []
    for k, m in moves {
      if q.dot2(u) >= m.span.0 - tol && q.dot2(u) <= m.span.1 + tol {
        reach.push(first + k)
      }
    }
    match reach {
      [one] => Some(one)
      _ => None
    }
  }
  let piece_along = (a : @values.Vec2, b : @values.Vec2) => {
    for k, m in moves {
      if runs_along(m.region, a, b) {
        return Some(first + k)
      }
    }
    None
  }
  let on_bend = (a : @values.Vec2, b : @values.Vec2) => {
    let lo = fmin(a.dot2(u), b.dot2(u))
    let hi = fmax(a.dot2(u), b.dot2(u))
    bent_chords.any(c => {
      let s = ch.spans[c]
      lo <= s.1 + tol && hi >= s.0 - tol
    })
  }
  let sheet_cuts = self.cuts_on(self.flat_places(), i)
  let anchors : Array[(Int32, Bool, Int32)] = []
  let rips : Array[(Int32, Joint, Joint)] = []
  let beside : Array[(Int32, Int32, (@values.Vec2, @values.Vec2))] = []
  for k, joint in self.joints {
    for on_a in [true, false] {
      let an = if on_a { joint.a } else { joint.b }
      if an.panel != i {
        continue
      }
      match joint.kind {
        RunsOn(_, _) => raise NotCovered("a fold beside a roll")
        Ripped(rip) => {
          let e = if on_a { rip.a } else { rip.b }
          let (s, x) = (side(e.0), side(e.1))
          if fmin(s, x) >= ba - tol {
            if piece_at(e.0) is Some(p) {
              anchors.push((k, on_a, p))
            }
          } else if fmax(s, x) > tol && on_bend(e.0, e.1) {
            let folds = if s >= ba - tol {
              piece_at(e.0)
            } else if x >= ba - tol {
              piece_at(e.1)
            } else {
              None
            }
            guard joint.a.panel != joint.b.panel &&
              folds is Some(p) &&
              part_rip(joint, rip, on_a, p, n, s0, ba, t, tol)
              is Some((kept, moved, lap, cut_edge)) else {
              raise Refused(ZONE_ON_JOINT)
            }
            rips.push((k, kept, moved))
            if lap is Some(r) {
              cuts.push(r)
            }
            beside.push(
              (p, if on_a { joint.b.panel } else { joint.a.panel }, cut_edge),
            )
          }
        }
        Bent(b) => {
          let left = left_along(an, b.length, sheet_cuts, tol)
          let left = if left.is_empty() { [(0.0, b.length)] } else { left }
          let mut lo = @double.infinity
          let mut hi = @double.neg_infinity
          for x in left {
            for e in [x.0, x.1] {
              let s = side(an.point(e))
              lo = fmin(lo, s)
              hi = fmax(hi, s)
            }
          }
          let end = an.point(b.length)
          if lo >= ba - tol {
            let p = match piece_along(an.origin, end) {
              Some(p) => Some(p)
              None => piece_at(an.origin)
            }
            if p is Some(p) {
              anchors.push((k, on_a, p))
            }
          } else if hi > tol && on_bend(an.origin, end) {
            raise Refused(FOLD_THROUGH_BEND)
          }
        }
      }
    }
  }
  // a piece that folds keeps clear of the panel beyond each rip it parts from
  for x in beside {
    let (p, other, _) = x
    let m = at(moves, p - first)
    let queue = []
    for a in anchors {
      let (k, on_a, q) = a
      let j = at(self.joints, k)
      if q == p && j.kind is Bent(_) {
        queue.push(if on_a { j.b.panel } else { j.a.panel })
      }
    }
    let turns_piece = !self.beyond_joints(queue, i).contains(other)
    let mut turning = [if turns_piece { m.region } else { stays }]
    for y in beside {
      if y.0 == p {
        let (from, into) = y.2
        let next = []
        for r in turning {
          next.append(half_of(r, into, from.dot2(into)))
        }
        turning = next
      }
    }
    let zone = minus([zone_of(m)], cuts)
    let joint : Joint = {
      a: { panel: i, origin: n.scale(s0) + u.scale(m.start), dir: u, },
      b: { panel: p, origin: n.scale(s0 + ba) + u.scale(m.start), dir: u, },
      kind: Bent(m.bend),
    }
    let step = step_across(joint, m.bend, rule)
    let held = if turns_piece { here } else { step.inverse().then(here) }
    let turned = if turns_piece { step.then(here) } else { held }
    let bent : Folded = { joint, bend: m.bend, rule, at: held, }
    let there = at(f.places, other)
    let region = at(self.panels, other).region
    if !turning.all(r => keeps_clear(zone, r, bent, turned, here, region, there)) {
      raise Refused(FOLD_INTO_NEIGHBOR)
    }
  }
  // each outline past the zone, by its index, on the piece it goes with
  let beyond = (
    k : Int32,
    segs : Array[@values.Seg2],
    out : Array[(Int32, Int32)],
    across : String?,
  ) => {
    let l : @values.Loop2 = { segs, }
    let (lo, hi) = loop_extent(l, n)
    if lo - s0 >= ba - tol {
      if segs.get(0) is Some(s) && piece_at(s.start()) is Some(p) {
        out.push((k, p))
      }
    } else if across is Some(what) && hi - s0 > tol {
      let (a, b) = loop_extent(l, u)
      if on_bend(u.scale(a), u.scale(b)) {
        raise SheetError::Refused(
          "the fold's bend zone runs through \{what}: not supported yet",
        )
      }
    }
  }
  let moved_cuts = []
  for k, c in self.cuts {
    if c.panel == i {
      beyond(k, c.region.outer.segs, moved_cuts, None)
    }
  }
  let moved_pockets = []
  for k, p in pockets {
    if p.panel == i {
      beyond(k, p.edges, moved_pockets, Some(p.what))
    }
  }
  let beads = []
  for k, b in self.beads {
    if b.panel == i {
      beyond(k, b.plan(t).footprint(b), beads, Some("a bead"))
    }
  }
  let loose = []
  for k, x in self.loose {
    if x.0 == i {
      beyond(k, x.1.outer.segs, loose, Some("a loose piece of the sheet"))
    }
  }
  Good({
    n,
    u,
    s0,
    width: ba,
    stays,
    moves,
    cuts,
    anchors,
    rips,
    moved_cuts,
    pockets: moved_pockets,
    beads,
    loose,
  })
}

///|
/// Makes a planned fold, by the feature `feature`. Gives the panel each pocket is on now.
fn Sheet::apply_fold(
  self : Sheet,
  f : FoldSetup,
  plan : FoldPlan,
  feature : String,
  pockets : Array[Footprint],
) -> (Sheet, Array[Int32]) raise SheetError {
  let i = f.panel
  let laid = self.laid_place()
  let out = self.copy()
  for a in plan.anchors {
    let (k, on_a, p) = a
    let j = at(out.joints, k)
    put(
      out.joints,
      k,
      if on_a {
        { ..j, a: { ..j.a, panel: p, }, }
      } else {
        { ..j, b: { ..j.b, panel: p, }, }
      },
    )
  }
  for r in plan.rips {
    put(out.joints, r.0, r.1)
  }
  for c in plan.moved_cuts {
    put(out.cuts, c.0, { ..at(out.cuts, c.0), panel: c.1, })
  }
  for x in plan.loose {
    put(out.loose, x.0, (x.1, at(out.loose, x.0).1))
  }
  for b in plan.beads {
    put(out.beads, b.0, { ..at(out.beads, b.0), panel: b.1, })
  }
  let on = pockets.map(p => p.panel)
  for p in plan.pockets {
    put(on, p.0, p.1)
  }
  for region in plan.cuts {
    out.cuts.push({ panel: i, region, })
  }
  out.set_region(i, plan.stays)
  let first = out.panels.length()
  let made = out.joints.length()
  let root = self.root(i)
  let after = match self.known.iter().find_first(k => k.0 == Face(root, true)) {
    Some((_, name)) => ":" + name
    None => ""
  }
  // the pieces' places along the line as drawn
  let way = f.line.1 - f.line.0
  let starts = plan.moves.map(m => {
    (plan.n.scale(plan.s0 + plan.width) + plan.u.scale(m.start)).dot2(way)
  })
  for k, m in plan.moves {
    let place = starts.filter(s => s < starts[k]).length() + 1
    out.panels.push({
      name: (feature + ":", after),
      region: m.region,
      made: Parted(i, feature, place),
      placed: false,
      wound: None,
    })
    out.joints.push({
      a: {
        panel: i,
        origin: plan.n.scale(plan.s0) + plan.u.scale(m.start),
        dir: plan.u,
      },
      b: {
        panel: first + k,
        origin: plan.n.scale(plan.s0 + plan.width) + plan.u.scale(m.start),
        dir: plan.u,
      },
      kind: Bent(m.bend),
    })
  }
  for r in plan.rips {
    out.joints.push(r.2)
  }
  // every panel bends join beyond the moving side goes with it
  let reached : Array[Int32] = []
  let queue = Array::makei(plan.moves.length(), k => first + k)
  while queue.pop() is Some(p) {
    for k, j in out.joints {
      if (k >= made && k < made + plan.moves.length()) || !(j.kind is Bent(_)) {
        continue
      }
      let other = if j.a.panel == p {
        j.b.panel
      } else if j.b.panel == p {
        j.a.panel
      } else {
        continue
      }
      if other != i && !reached.contains(other) {
        reached.push(other)
        queue.push(other)
      }
    }
  }
  for p in reached {
    put(out.panels, p, { ..at(out.panels, p), placed: false, })
  }
  if !out.panels.any(p => p.placed) {
    put(out.panels, i, { ..at(out.panels, i), placed: true, })
  }
  // the panel that was folded stays where it is, and so does the flat
  let now = at(out.places(), i)
  let out = if reached.contains(0) {
    { ..out, place: out.place.then(now.inverse()).then(f.place()), }
  } else {
    out
  }
  let out = {
    ..out,
    roots: out.roots.map(r => {
      if reached.contains(r.0) {
        (r.0, r.1.then(now.inverse()).then(f.place()))
      } else {
        r
      }
    }),
  }
  let out = if reached.contains(out.laid) {
    { ..out, flat_place: Some(laid), }
  } else {
    out
  }
  (out, on)
}

///|
/// The sheet with its flat panel under the line from `a` to `b` bent along it by `angle`
/// (radians), at `radius` or the rule's: up from the sheet's surface, or with `flip` the other
/// way. `position`: where the bend lies to the line, `centerline`, `start`, `end` or `mould`.
/// `stays`: the side that stays, where the design says; else the one `fixed` lies on, or the one
/// with more of the sheet. `pockets`: what is cut into the panels and not through them; the
/// panel each is on afterwards comes back.
pub fn Sheet::fold(
  self : Sheet,
  a : @values.Vec3,
  b : @values.Vec3,
  angle~ : Double,
  radius? : Double,
  position~ : String = "centerline",
  flip~ : Bool = false,
  fixed? : @values.Vec3,
  stays? : FoldSide,
  as_before~ : Bool = false,
  pockets~ : Array[Footprint] = [],
  feature~ : String,
) -> (Made, Array[Int32]) raise SheetError {
  self.refuse_wound()
  guard !self.unfolded else {
    raise Refused("refold the sheet before folding it")
  }
  let radius = radius.unwrap_or(self.rule.bend_radius)
  guard angle.is_finite() &&
    radius.is_finite() &&
    a.is_finite() &&
    b.is_finite() else {
    raise Broken("a fold's length that is no number")
  }
  let f = self.fold_setup(a, b, angle, radius, flip)
  let notes = self.side_notes(f, fixed, stays, as_before)
  let stays = match stays {
    Some(s) => s
    None => self.fold_side_of(f, position, fixed, as_before, pockets)
  }
  let n = if stays is Left { f.across } else { -f.across }
  match self.plan_fold(f, n, position, pockets) {
    Good(plan) => {
      let (sheet, on) = self.apply_fold(f, plan, feature, pockets)
      (sheet.built(feature, notes), on)
    }
    Cannot(why) | Bad(why) => raise Refused(why)
  }
}

///|
/// Each face's roles by the folds that parted its panel, for the faces of panels in more than one
/// piece; empty for any other.
fn Sheet::faces_by_fold(
  self : Sheet,
  faces : Array[SheetFace],
) -> Array[Array[String]] {
  faces.map(x => {
    guard x is Cap(panel~, ..) else { return [] }
    let root = self.root(panel)
    let mut pieces = 0
    for k, _ in self.panels {
      if self.root(k) == root {
        pieces += 1
      }
    }
    if pieces < 2 {
      []
    } else {
      self.fold_roles(panel)
    }
  })
}

///|
/// The panel whose faces panel `i`'s are pieces of: the one folds parted it from, else itself.
fn Sheet::root(self : Sheet, i : Int32) -> Int32 {
  let mut p = i
  for _ in 0..<self.panels.length() {
    guard self.panels.get(p) is Some({ made: Parted(from, _, _), .. }) else {
      break
    }
    p = from
  }
  p
}

///|
/// The folds' roles of the piece of its panel's faces that panel `i` is: `F30:fold:1` where that
/// fold folded it, `F30:fold:stay` where it stayed. None where no fold parted the panel.
fn Sheet::fold_roles(self : Sheet, i : Int32) -> Array[String] {
  let chain = [i]
  for _ in 0..<self.panels.length() {
    guard chain.last() is Some(p) &&
      self.panels.get(p) is Some({ made: Parted(from, _, _), .. }) else {
      break
    }
    chain.push(from)
  }
  let out : Array[String] = []
  let folded = []
  for k in chain {
    if self.panels.get(k) is Some({ made: Parted(_, feature, place), .. }) {
      folded.push(feature)
      let role = "\{feature}:fold:\{place}"
      // a jog folds twice
      if !out.contains(role) {
        out.push(role)
      }
    }
  }
  for k, p in self.panels {
    guard p.made is Parted(from, feature, _) else { continue }
    if folded.contains(feature) {
      continue
    }
    guard chain.search(from) is Some(x) else { continue }
    // unless the piece had left that panel before
    if x == 0 || chain[x - 1] > k {
      let role = "\{feature}:fold:stay"
      if !out.contains(role) {
        out.push(role)
      }
    }
  }
  out
}
