// A tab: the closed profiles of a sketch on a flat panel's face join that panel's outline, through
// the thickness. `SurfaceSheet::add_tab` of `crates/doc/src/sheet_surface_tab.rs`.

///|
/// The largest coordinate a tab's profile may reach, in mm: past it the planar booleans lose the
/// sheet's tolerance.
const FAR : Double = 1.0e7

///|
pub const TAB_OFF_SHEET : String = "draw the tab on a flat face of a sheet metal body (either side), or in a plane level with one"

///|
const TAB_APART : String = "the tab must touch or overlap the outline of the face it is drawn on: draw it from an edge of that face out"

///|
const TAB_IN_BEND : String = "the tab reaches into a bend: keep it on the flat of its panel, clear of the bend zones"

///|
const TAB_OVERLAPS : String = "the tab would overlap another panel of the sheet once folded or in the flat pattern"

///|
pub const TAB_SEVERAL : String = "not supported yet: a tab that would join more than one panel; draw it out from an edge of one panel only"

///|
const TAB_ADDS_NOTHING : String = "the tab adds no material: it lies inside the face already; draw it out past an edge of the face"

///|
const TAB_PAST_BEND : String = "not supported yet: a tab that fills where a cut took a bend away must end before the far side of that bend; past it, the tab would run into the next panel in the flat pattern"

///|
const TAB_CUT_AWAY : String = "not supported yet: part of the tab would still be cut away in the flat pattern, by another cut or a relief; keep the tab clear of them"

///|
/// What two sets of regions share.
fn shared_by(
  a : Array[@values.Region2],
  b : Array[@values.Region2],
) -> Array[@values.Region2] raise SheetError {
  let out = []
  for x in a {
    for y in b {
      out.append(common(x, y))
    }
  }
  out
}

///|
/// The sheet with the closed `regions` of a sketch in `plane` joined to the flat panel whose face
/// (either side) the plane lies in. Where the plane lies in the faces of several panels, the one
/// that takes them: a tab more than one would take is refused.
pub fn Sheet::tab(
  self : Sheet,
  plane : @values.Plane,
  regions : Array[@values.Region2],
  feature~ : String,
) -> Made raise SheetError {
  self.with_tab(plane, regions).built(feature, [])
}

///|
/// Why the sheet can't have this tab; none where it can.
pub fn Sheet::refuses_tab(
  self : Sheet,
  plane : @values.Plane,
  regions : Array[@values.Region2],
) -> SheetError? {
  try {
    ignore(self.with_tab(plane, regions))
    None
  } catch {
    e => Some(e)
  }
}

///|
/// The sheet with the tab, not built yet.
fn Sheet::with_tab(
  self : Sheet,
  plane : @values.Plane,
  regions : Array[@values.Region2],
) -> Sheet raise SheetError {
  guard !self.unfolded else {
    raise Refused("refold the sheet before adding a tab")
  }
  guard !regions.is_empty() else {
    raise Refused("the tab needs a closed profile")
  }
  let near = (p : @values.Vec2) => {
    p.x.is_finite() && p.y.is_finite() && p.x.abs() < FAR && p.y.abs() < FAR
  }
  guard plane.origin.is_finite() &&
    plane.x.is_finite() &&
    plane.y.is_finite() &&
    regions.all(r => {
      edges_of(r).all(s => {
        near(s.start()) && near(s.end()) && near(s.point_at(0.5))
      })
    }) else {
    raise Refused(TAB_OFF_SHEET)
  }
  for r in regions {
    for s in edges_of(r) {
      known_seg(s)
    }
  }
  let t = self.rule.thickness
  let places = self.places()
  let normal = plane.normal()
  let mut first : SheetError? = None
  let took : Array[Sheet] = []
  for i, _ in self.panels {
    let frame = at(places, i)
    let z = (plane.origin - frame.shift).dot(frame.z)
    if frame.z.cross(normal).len() > 1.0e-6 ||
      !(z.abs() < 1.0e-6 || (z - t).abs() < 1.0e-6) {
      continue
    }
    // The profile in the panel's chart.
    let back = frame.inverse()
    let map = (p : @values.Vec2) => {
      let q = back.point(plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y))
      v2(q.x, q.y)
    }
    let x = back.vector(plane.x)
    let turn = @det.atan2(x.y, x.x)
    let over = normal.dot(frame.z) < 0.0
    let profile = regions.map(r => charted(r, map, turn, over))
    took.push(
      self.tab_on(i, profile) catch {
        NotCovered(why) => raise NotCovered(why)
        e => {
          if first is None {
            first = Some(e)
          }
          continue
        }
      },
    )
  }
  match (took, first) {
    ([work], _) => work
    ([_, ..], _) => raise Refused(TAB_SEVERAL)
    ([], Some(e)) => raise e
    ([], None) => raise Refused(TAB_OFF_SHEET)
  }
}

///|
/// `r` with its outer loop counter-clockwise and its holes clockwise.
fn oriented(r : @values.Region2) -> @values.Region2 {
  { outer: r.outer.ccw(), holes: r.holes.map(h => h.ccw().run_back()), }
}

///|
/// The sheet with `profile` (panel `i`'s chart) joined to panel `i`'s outline. Where it meets the
/// sheet's cuts across joints, it also gives back what they took there, or it is refused.
fn Sheet::tab_on(
  self : Sheet,
  i : Int32,
  profile : Array[@values.Region2],
) -> Sheet raise SheetError {
  let region = at(self.panels, i).region
  let flat = self.flat()
  let here = at(flat.places, i)
  // The sheet's cuts across joints that the profile meets, each in panel `i`'s chart.
  let met = []
  for k, c in self.cuts {
    let cut = carried(
      here.inverse(),
      carried(at(flat.places, c.panel), c.region),
    )
    if area_of(shared_by(profile, [cut])) > 1.0e-6 {
      met.push((k, cut))
    }
  }
  // Across each of the panel's joints, along its length, is the bend's zone or the next panel: no
  // part of this one. These are the strips there, along what `cuts` leave of each bend: where a
  // cut took a bend away, the tab may fill the gap.
  let corners = []
  for r in [region, ..profile] {
    for s in r.outer.segs {
      let b = seg_box(s)
      corners.push(b.0)
      corners.push(b.1)
    }
  }
  let (lo, hi) = box_of(corners)
  let reach = ((hi - lo).len2() + lo.len2() + hi.len2() + 1.0) * 4.0
  let across = (cuts : Array[@values.Region2]) => {
    let strips = []
    for j in self.joints {
      let (length, bend) = match j.kind {
        Bent(b) => (b.length, true)
        Ripped(r) => (r.a.0.dist2(r.a.1), false)
      }
      for side in [(j.a, -1.0), (j.b, 1.0)] {
        let (an, away) = side
        if an.panel != i {
          continue
        }
        let left = if bend && !cuts.is_empty() {
          left_along(an, length, cuts, 1.0e-6)
        } else {
          [(0.0, length)]
        }
        let across = an.dir.left().scale(away)
        for s in left {
          let (p, q) = (an.point(s.0), an.point(s.1))
          strips.push(
            oriented(
              polygon([p, q, q + across.scale(reach), p + across.scale(reach)]),
            ),
          )
        }
      }
    }
    strips
  }
  let whole = across([])
  if met.is_empty() {
    self.join_outline(i, profile, region, whole, flat)
  } else {
    self.fill_cuts(
      i,
      profile,
      region,
      across(met.map(m => m.1)),
      whole,
      flat,
      met,
    )
  }
}

///|
/// The sheet with `profile` joined to panel `i`'s outline `region`, as it is: no part of it in the
/// `strips` across the panel's joints.
fn Sheet::join_outline(
  self : Sheet,
  i : Int32,
  profile : Array[@values.Region2],
  region : @values.Region2,
  strips : Array[@values.Region2],
  flat : Flat,
) -> Sheet raise SheetError {
  clear_of(profile, strips)
  let one = joined_to(region, profile)
  let added = minus([one], [region])
  if area_of(added) <= 1.0e-6 * fmax(region.area(), 1.0) {
    raise Refused(TAB_ADDS_NOTHING)
  }
  // Folded, what the tab adds must stay clear of the sheet's other pieces.
  self.clear_folded(i, added, flat, p => p == OfPanel(i))
  let out = self.copy()
  out.set_region(i, one)
  out.flat_apart()
  out
}

///|
/// Flat, no piece of the sheet may run onto another.
fn Sheet::flat_apart(self : Sheet) -> Unit raise SheetError {
  let pieces = self.flat().pieces()
  let boxes = pieces.map(p => {
    let ends = []
    for s in edges_of(p.1) {
      let b = seg_box(s)
      ends.push(b.0)
      ends.push(b.1)
    }
    box_of(ends)
  })
  let mut twice = 0.0
  for i, p in pieces {
    for k in (i + 1)..<pieces.length() {
      if !apart(at(boxes, i), at(boxes, k)) {
        twice += area_of(common(p.1, pieces[k].1))
      }
    }
  }
  let all = pieces.fold(init=0.0, (s, p) => s + p.1.area())
  if twice > 1.0e-6 * fmax(all, 1.0) {
    raise Refused(TAB_OVERLAPS)
  }
}

///|
/// Folded, `added` (panel `i`'s chart) must stay clear of the sheet's other pieces as they were
/// before the tab, those that are `mine` left out: a face on a face is clear.
fn Sheet::clear_folded(
  self : Sheet,
  i : Int32,
  added : Array[@values.Region2],
  flat : Flat,
  mine : (Piece) -> Bool,
) -> Unit raise SheetError {
  let by = fmax(self.rule.thickness * 1.0e-3, 1.0e-6)
  let places = self.places()
  let level = (p : Int32) => Level(at(flat.places, p).inverse(), at(places, p))
  let others = []
  for p in flat.pieces() {
    if mine(p.0) {
      continue
    }
    let lay = match p.0 {
      OfPanel(k) | TabOf(panel=k, ..) => level(k)
      OfZone(z) => {
        let zone = at(flat.zones, z)
        guard self.bend(zone.joint) is Some((joint, bend)) else {
          raise Broken("a zone of no bend")
        }
        Round(zone.frame, joint, bend, at(places, joint.a.panel))
      }
    }
    others.push(Lump::of(p.1, lay, self.rule))
  }
  for l in self.loose {
    others.push(
      Lump::of(carried(at(flat.places, l.0), l.1), level(l.0), self.rule),
    )
  }
  for r in added {
    let tab = Lump::of(carried(at(flat.places, i), r), level(i), self.rule)
    for o in others {
      let part = (lo : Double, hi : Double, l : Double, h : Double) => {
        fmin(hi, h) - fmax(lo, l) > by
      }
      if part(tab.lo.x, tab.hi.x, o.lo.x, o.hi.x) &&
        part(tab.lo.y, tab.hi.y, o.lo.y, o.hi.y) &&
        part(tab.lo.z, tab.hi.z, o.lo.z, o.hi.z) &&
        (tab.runs_into(o, self.rule, by) || o.runs_into(tab, self.rule, by)) {
        raise Refused(TAB_OVERLAPS)
      }
    }
  }
}

///|
/// The sheet with the tab `profile` (panel `i`'s chart), which meets the sheet's cuts across
/// joints `met`: each of those cuts loses what the profile covers of it. What it gives back of a
/// bend's zone rides flat with the panel; the rest joins the outline. `strips` are the strips
/// across the panel's joints along what the met cuts leave of each bend, where no part of the
/// profile may lie, and `whole` those along each whole joint, past which what the profile covers
/// of a cut is given back to the cut's pieces only. The flat it makes is checked against the one
/// before, `flat`.
fn Sheet::fill_cuts(
  self : Sheet,
  i : Int32,
  profile : Array[@values.Region2],
  region : @values.Region2,
  strips : Array[@values.Region2],
  whole : Array[@values.Region2],
  flat : Flat,
  met : Array[(Int32, @values.Region2)],
) -> Sheet raise SheetError {
  clear_of(profile, strips)
  let tiny = 1.0e-6 * fmax(joined_to(region, profile).area(), 1.0)
  let here = at(flat.places, i)
  let (riding, rest) = flat.riding_with(i)
  let before = union_all(riding)
  // The profile touches what the panel has built: no part of what it joins floats apart.
  for r in union_all([..before, ..profile]) {
    if area_of(shared_by([r], before)) <= tiny {
      raise Refused(TAB_APART)
    }
  }
  let taken = union_all(met.map(m => m.1))
  let back = shared_by(profile, taken)
  // What it gives back past a joint's line belongs to the pieces the cuts took it from: the
  // outline there would lie on them in the flat.
  let past = shared_by(back, union_all(whole))
  let outline = if area_of(past) > tiny {
    minus(profile, past)
  } else {
    profile
  }
  let one = if outline.is_empty() {
    region
  } else {
    joined_to(region, outline) catch {
      _ => joined_to(region, profile)
    }
  }
  // Past the far side of a bend it fills, what it gives back runs along the line where the bend's
  // other panel begins in the flat.
  for zone in flat.zones {
    let far = if zone.panels.0 == i {
      zone.far
    } else if zone.panels.1 == i {
      zone.near
    } else {
      continue
    }
    for r in back {
      if lies_along(carried(here, r), far) {
        raise Refused(TAB_PAST_BEND)
      }
    }
  }
  let out = self.copy()
  out.cuts.clear()
  for k, c in self.cuts {
    if !met.any(m => m.0 == k) {
      out.cuts.push(c)
      continue
    }
    let onto = at(flat.places, c.panel).inverse()
    let cover = profile.map(r => oriented(carried(onto, carried(here, r))))
    // What is left of the cut, however small, stays cut.
    for r in minus([c.region], cover) {
      out.cuts.push({ panel: c.panel, region: oriented(r), })
    }
  }
  out.set_region(i, one)
  let (riding, rest_after) = out.flat().riding_with(i)
  // No other piece changes.
  let changed = (zones : Bool) => {
    [..rest, ..rest_after].any(x => {
      let sum = (of : Array[(Piece, Double)]) => {
        of.fold(init=0.0, (s, p) => if p.0 == x.0 { s + p.1 } else { s })
      }
      (x.0 is OfZone(_)) == zones && (sum(rest) - sum(rest_after)).abs() > tiny
    })
  }
  if changed(false) {
    raise Refused(TAB_PAST_BEND)
  }
  if changed(true) {
    raise Refused(TAB_IN_BEND)
  }
  // All it gives back rides with the panel.
  let after = union_all(riding)
  if area_of(minus(back, after)) > tiny {
    raise Refused(TAB_CUT_AWAY)
  }
  let added = minus(after, before)
  if area_of(added) <= tiny {
    raise Refused(TAB_ADDS_NOTHING)
  }
  self.clear_folded(i, added, flat, p => {
    match p {
      OfPanel(p) | TabOf(panel=p, ..) => p == i
      OfZone(_) => false
    }
  })
  out.flat_apart()
  out
}

///|
/// No part of `profile` lies in `strips`, the strips across its panel's joints.
fn clear_of(
  profile : Array[@values.Region2],
  strips : Array[@values.Region2],
) -> Unit raise SheetError {
  for strip in strips {
    if area_of(shared_by(profile, [strip])) > 1.0e-6 {
      raise Refused(TAB_IN_BEND)
    }
  }
}

///|
/// `region` joined with `profile`, which must make one region: the profile touches or overlaps the
/// outline.
fn joined_to(
  region : @values.Region2,
  profile : Array[@values.Region2],
) -> @values.Region2 raise SheetError {
  guard union_all([region, ..profile]) is [one] else {
    raise Refused(TAB_APART)
  }
  oriented(one)
}

///|
/// The pieces of the flat that ride with panel `i` (its own and the pieces of zone left joined to
/// it only), in its chart; and the area of every other piece.
fn Flat::riding_with(
  self : Flat,
  i : Int32,
) -> (Array[@values.Region2], Array[(Piece, Double)]) raise SheetError {
  let back = at(self.places, i).inverse()
  let riding = []
  let rest = []
  for p in self.pieces() {
    match p.0 {
      OfPanel(k) | TabOf(panel=k, ..) if k == i =>
        riding.push(carried(back, p.1))
      _ => rest.push((p.0, p.1.area()))
    }
  }
  (riding, rest)
}
