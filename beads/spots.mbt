// A weld of spots: where they lie on the top sheet, the sheets each goes through, and their
// bodies. Ported from `crates/feature-weld/src/weld_build.rs`.

///|
/// How far under the picked sheet the next one is looked for.
const STACK_REACH = 10.0

///|
/// The most spots a row takes.
const MOST_ROW_SPOTS = 10000.0

///|
/// How deep a fusion weld reaches into the second sheet, as a share of its thickness.
const FUSION_DEPTH = 0.5

///|
/// What a spot's process makes of it (ISO 4063).
priv enum Heat {
  Resistance
  Projection
  /// Narrowing with depth, as a beam's is, or not.
  Fusion(tapered~ : Bool)
}

///|
fn heat_of(s : @weld.Settings) -> Heat raise Refusal {
  match s.process {
    None => Resistance
    Some(p) =>
      if p.has_prefix("23") {
        Projection
      } else if p.has_prefix("2") || p.has_prefix("41") {
        Resistance
      } else if p.has_prefix("43") || p.has_prefix("51") || p.has_prefix("52") {
        Fusion(tapered=true)
      } else if p.has_prefix("1") {
        Fusion(tapered=false)
      } else {
        refuse("not built yet: a spot or seam weld of this process")
      }
  }
}

///|
fn size_named(s : @weld.Settings, key : String) -> Double raise Refusal {
  match s.size.get(key) {
    Some(x) => x
    None => refuse("the weld has no size \{key}")
  }
}

///|
fn picked_at(p : Picked) -> Vec3 raise Refusal {
  match p.at {
    Some(q) => q
    None => picks_refused("a pick needs the point picked on it")
  }
}

///|
/// How far the spots of a row lie from the edge's ends, from each other, and in from the edge.
priv struct RowLayout {
  end_gap : Double?
  spacing : Double?
  inset : Double
}

///|
/// Where a weld's spots lie: the picks of its top sheet, that sheet, each spot's face and point.
priv struct SpotPlaces {
  points : Array[Picked]
  top : Int32
  places : Array[(Int32, Vec3)]
  row : RowLayout?
}

///|
fn spot_places(
  s : @weld.Settings,
  parts : Array[Part],
) -> SpotPlaces raise Refusal {
  let points = picked(s, "point", parts)
  if points.any(p => p.edge) {
    picks_refused("a spot is picked on a face or at a point, not on an edge")
  }
  let fixed = s.picks.get("point").unwrap_or([]).filter_map(p => p.point)
  let top = match (points, fixed) {
    ([p, ..], _) => p.part
    ([], [q, ..]) => {
      let mut on : Int32? = None
      for i, part in parts {
        if on is None && part.distance(q, TOUCH) <= TOUCH {
          on = Some(i)
        }
      }
      match on {
        Some(i) => i
        None => picks_refused("the point picked for a spot is on no part")
      }
    }
    ([], []) =>
      picks_refused("a spot weld needs a place on the top sheet in `point`")
  }
  let body = parts[top]
  if s.size.contains("o") {
    let (places, row) = spot_row(s, picked(s, "line", parts), points, top, body)
    return { points, top, places, row: Some(row), }
  }
  let places = []
  if fixed.is_empty() {
    for p in points {
      if p.part == top {
        places.push((p.index, picked_at(p)))
      }
    }
  } else {
    for q in fixed {
      let own = match points.iter().find_first(p => p.part == top) {
        Some(p) if body.nearest(p.index, q, TOUCH) is Some(_) => Some(p.index)
        _ => body.face_within(q, TOUCH)
      }
      guard own is Some(face) else {
        picks_refused("a point picked for a spot is not on the top sheet")
      }
      places.push((face, body.nearest(face, q, TOUCH).unwrap_or(q)))
    }
  }
  { points, top, places, row: None, }
}

///|
/// The line a row of spots lies on, `inset` into a face from one of its edges: its length, the
/// point so far along it, and whether it closes. `None` where it leaves the face.
fn row_line(
  body : Part,
  edge : Int32,
  face : Int32,
  inset : Double,
) -> (Double, (Double) -> Vec3, Bool)? raise Refusal {
  let one = body.brep.edges[edge]
  if !body.flat(face) {
    uncovered("a row of spots on a curved face")
  }
  if !one.uses.any(u => u.face == face) {
    refuse_row()
  }
  let on = (q : Vec3) => body.nearest(face, q, 1.0e-6) is Some(_)
  match one.curve {
    Line(..) => {
      let ends = body.edges()[edge].1
      let (a, b) = (ends[0], ends[ends.length() - 1])
      guard unit(b - a) is Some(along) else { return None }
      let long = length(b - a)
      let mid = (a + b).scale(0.5)
      let side = cross(body.normal(face, mid), along)
      let step = 1.0e-3 * long.min(inset).min(1.0)
      let side = if on(mid + side.scale(step)) {
        side
      } else if on(mid - side.scale(step)) {
        -side
      } else {
        return None
      }
      let from = a + side.scale(inset)
      for cut in body.crossings(face, from, along) {
        if cut.0 > 1.0e-6 && cut.0 < long - 1.0e-6 {
          return None
        }
      }
      if !on(from + along.scale(0.5 * long)) {
        return None
      }
      Some((long, d => from + along.scale(d), false))
    }
    Circle(frame~, radius~) => {
      let (t0, t1) = body.arc(edge, frame)
      let way = (t : Double) => {
        frame.x_axis.scale(@det.cos(t)) + frame.y_axis.scale(@det.sin(t))
      }
      let mid = 0.5 * (t0 + t1)
      let step = 1.0e-3 * radius.min(inset).min(1.0)
      let r = if on(frame.origin + way(mid).scale(radius + step)) {
        radius + inset
      } else {
        radius - inset
      }
      if r <= 1.0e-6 {
        return None
      }
      for k in 0..<=96 {
        let t = t0 + (t1 - t0) * k.to_double() / 96.0
        if !on(frame.origin + way(t).scale(r)) {
          return None
        }
      }
      Some(
        (
          r * (t1 - t0),
          d => frame.origin + way(t0 + d / r).scale(r),
          one.vertices.0 == one.vertices.1,
        ),
      )
    }
    _ => uncovered("a row of spots along this edge")
  }
}

///|
fn[T] refuse_row() -> T raise Refusal {
  picks_refused(
    "the row's spots, `o` in from its edge, fall off the face beside it: give a smaller `o`",
  )
}

///|
/// The spots of a row along an edge of the top sheet.
fn spot_row(
  s : @weld.Settings,
  line : Array[Picked],
  points : Array[Picked],
  top : Int32,
  body : Part,
) -> (Array[(Int32, Vec3)], RowLayout) raise Refusal {
  guard line is [edge] else {
    picks_refused("a row of spots is laid along one edge in `line`")
  }
  if !edge.edge || edge.part != top {
    picks_refused(
      "a row of spots is laid along an edge of the top sheet in `line`",
    )
  }
  guard points.iter().find_first(p => p.part == top && !p.edge) is Some(face) else {
    picks_refused(
      "a row of spots needs a click in `point` on the top sheet's face beside its edge",
    )
  }
  picked_at(face) |> ignore
  if edge.index < 0 || edge.index >= body.brep.edges.length() {
    picks_refused("the row's edge is not in the top sheet")
  }
  let inset = size_named(s, "o")
  guard row_line(body, edge.index, face.index, inset)
    is Some((long, at, closed)) else {
    refuse_row()
  }
  let too_many = () => {
    picks_refused(
      "a row of spots by pitch would lay more than 10000 spots: give a larger pitch",
    )
  }
  let along = []
  let (end_gap, spacing) = match (s.size.get("n"), s.size.get("e")) {
    (Some(n), _) => {
      let n = n.clamp(min=1.0, max=MOST_ROW_SPOTS).to_int()
      let share = long / n.to_double()
      for i in 0..<n {
        along.push((i.to_double() + 0.5) / n.to_double() * long)
      }
      (if closed { None } else { Some(share / 2.0) }, share)
    }
    (None, Some(pitch)) if closed => {
      let n = (long / pitch * (1.0 + 1.0e-9)).floor().max(1.0)
      if n > MOST_ROW_SPOTS {
        too_many()
      }
      for i in 0..<n.to_int() {
        along.push(i.to_double() * pitch)
      }
      (None, pitch)
    }
    (None, Some(pitch)) => {
      let n = (long / pitch).floor() + 1.0
      if n > MOST_ROW_SPOTS {
        too_many()
      }
      let first = (long - (n - 1.0) * pitch) / 2.0
      for i in 0..<n.to_int() {
        along.push(first + i.to_double() * pitch)
      }
      (Some(first), pitch)
    }
    (None, None) => refuse("the weld has no size e")
  }
  let places = []
  for d in along {
    match body.nearest(face.index, at(d), TOUCH) {
      Some(q) => places.push((face.index, q))
      None =>
        picks_refused("a spot of the row falls off the face beside its edge")
    }
  }
  (
    places,
    {
      end_gap,
      spacing: if along.length() > 1 {
        Some(spacing)
      } else {
        None
      },
      inset,
    },
  )
}

///|
/// What a row lies closer than ISO 14373 recommends (clauses 7 and 11): 1.25 diameters from the
/// edge and its ends, 16 sheet thicknesses apart.
fn row_notices(
  row : RowLayout,
  d : Double,
  thinnest : Double?,
) -> Array[Notice] {
  let near = 1.25 * d
  let out : Array[Notice] = []
  if row.end_gap is Some(gap) && gap < near {
    out.push(SpotRow(rule="row_end_gap", value=gap, passes=near))
  }
  if row.inset < near {
    out.push(SpotRow(rule="row_inset", value=row.inset, passes=near))
  }
  if (row.spacing, thinnest) is (Some(apart), Some(t)) && apart < 16.0 * t {
    out.push(SpotRow(rule="row_spacing", value=apart, passes=16.0 * t))
  }
  out
}

///|
/// The parts a spot goes through, the top one first: those the weld names, else those its line
/// meets a little way down.
fn spot_stack(
  top : Int32,
  face : Int32,
  named : Array[Int32],
  at : Vec3,
  parts : Array[Part],
) -> Array[Int32] raise Refusal {
  let order = named.filter(i => i != top)
  if order.is_empty() {
    let n = -parts[top].normal(face, at)
    let hits = []
    for i, part in parts {
      if i == top || part.beyond(at, STACK_REACH + 1.0) {
        continue
      }
      if part.hits_from(at, n) is [first, ..] && first.distance <= STACK_REACH {
        hits.push((first.distance, i))
      }
    }
    hits.sort_by((a, b) => {
      let by = a.0.compare(b.0)
      if by == 0 {
        a.1.compare(b.1)
      } else {
        by
      }
    })
    order.append(hits.map(h => h.1))
  }
  [top, ..order]
}

///|
/// Whether a sheet past the second stands apart from the stack.
fn apart_past_second(faults : Array[SpotFault]) -> Bool {
  faults.any(f => f is (Off(sheet~, ..) | Into(sheet~, ..)) && sheet >= 2)
}

///|
/// A resistance spot's site: on flat sheets as they are, on curved ones where they touch. Whether
/// its bodies are made on the faces themselves, too.
fn resistance_site(
  sheets : Array[Part],
  face : Int32,
  at : Vec3,
  d : Double,
) -> Result[(SpotSite, Bool), SpotWhy] raise Refusal {
  match flat_site(sheets, face, at, d, false) {
    Ok(found) =>
      match curved_site(sheets, face, at, d) {
        Ok(site) => {
          site.faults.append(found.faults)
          Ok((site, true))
        }
        Err(Apart(_) | Pressed(_)) => Ok((found, false))
        Err(why) => Err(why)
      }
    Err(NotFlat(_)) =>
      match curved_site(sheets, face, at, d) {
        Ok(site) => Ok((site, true))
        Err(Apart(_) | Pressed(_) as why) =>
          Err(apart_on_curved(sheets, face, at).unwrap_or(why))
        Err(why) => Err(why)
      }
    Err(why) => Err(why)
  }
}

///|
/// The radius of the round bar the part is at `at`; `None` for a sheet, curved or not.
fn round_bar(body : Part, face : Int32, at : Vec3) -> Double? raise Refusal {
  if body.flat(face) {
    return None
  }
  let skin = Skin::of(body, face, at)
  let radius = match skin.form {
    Bent(radius~, full=true, ..) | Ball(radius~, full=true, ..) => radius
    _ => return None
  }
  let mut through = @double.infinity
  for hit in body.hits_from(at, -skin.out) {
    if hit.distance > TOUCH {
      through = through.min(hit.distance)
    }
  }
  if through.is_finite() && through >= radius - TOUCH {
    Some(radius)
  } else {
    None
  }
}

///|
/// A spot's mark on a face: a thin disc.
fn spot_mark(
  body : Part,
  face : Int32,
  at : Vec3,
  d : Double,
) -> Part raise Refusal {
  column(at, body.normal(face, at), d / 2.0, 0.0, MARK_HEIGHT)
}

///|
/// The mark under two flat sheets lying one over the other; `None` for any other stack.
fn mark_below(
  top : Part,
  face : Int32,
  at : Vec3,
  sheets : Array[Part],
  d : Double,
) -> Part? raise Refusal {
  guard sheets is [_, lower] else { return None }
  let into = -top.normal(face, at)
  let hits = lower.hits_from(at - into.scale(0.01), into)
  guard hits.last() is Some(far) && lower.flat(far.face) else { return None }
  let out = lower.normal(far.face, far.point)
  if dot(out, into) < 0.999 {
    return None
  }
  Some(column(far.point, out, d / 2.0, 0.0, MARK_HEIGHT))
}

///|
/// A fusion spot through two sheets: the cap on the first and the zone down into the second.
fn fusion_spot(
  site : SpotSite,
  w : Double,
  tapered : Bool,
) -> Array[Part] raise Refusal {
  if site.sheets.length() != 2 {
    refuse("a fusion weld on other than two sheets")
  }
  let (t1, t2) = (site.sheets[0].thickness(), site.sheets[1].thickness())
  let (a, b) = if tapered { (0.5 * w, 0.175 * w) } else { (0.35 * w, 0.35 * w) }
  if (0.05 * w).min(b) < ZONE {
    refuse(
      "a fusion weld so small that a piece of it is thinner than the zone tolerance",
    )
  }
  let line = (x0, y0, x1, y1) => {
    Seg2::Line(a={ x: x0, y: y0, }, b={ x: x1, y: y1, })
  }
  let (r, h) = (0.5 * w, 0.08 * w)
  let round = dish_radius(r, h)
  let { at, normal, } = site.frame
  let deep = FUSION_DEPTH * t2
  [
    turned_round(at, normal, [
      line(0.0, -t1, r, -t1),
      dish_arc(round - h - t1, round, -1.0, r, 0.0),
      line(0.0, -t1 - h, 0.0, -t1),
    ]),
    turned_round(at, normal, [
      line(0.0, -t1, a, -t1),
      line(a, -t1, b, deep),
      line(b, deep, 0.0, deep),
      line(0.0, deep, 0.0, -t1),
    ]),
  ]
}

///|
/// What is off in a spot's stack, told with the name of the part.
fn fit_up(
  fault : SpotFault,
  order : Array[Int32],
  parts : Array[Part],
  projection? : Int32,
) -> Notice {
  let part = match order.get(fault.sheet()) {
    Some(i) => parts[i].name
    None => "sheet \{fault.sheet()}"
  }
  FitUp(
    part=match projection {
      Some(i) => "\{part} (projection \{i})"
      None => part
    },
    what=match fault {
      Off(by~, ..) => "stands \{fixed(by, 2)} mm off the sheet before it"
      Into(by~, ..) => "is pressed \{fixed(by, 2)} mm into the sheet before it"
      Leaning(angle~, ..) =>
        "has a face tilted \{fixed(angle * 180.0 / PI, 1)}° off square to the line"
    },
  )
}

///|
/// The spots whose sheets aren't those of the first that joins any.
fn stacks_differ(
  orders : Array[(Int32, Array[Int32])],
  parts : Array[Part],
) -> Array[Notice] {
  let names = (order : Array[Int32]) => order.map(i => parts[i].name)
  let out : Array[Notice] = []
  if orders is [(first_spot, first), .. rest] {
    for one in rest {
      if one.1 != first {
        out.push(
          StackDiffers(
            spot=one.0,
            sheets=names(one.1),
            first_spot~,
            first=names(first),
          ),
        )
      }
    }
  }
  out
}

///|
/// The bodies of a spot weld.
fn build_spots(s : @weld.Settings, parts : Array[Part]) -> Making raise Refusal {
  let { points, top, places, row, } = spot_places(s, parts)
  let area = picked(s, "area", parts)
  let body = parts[top]
  let skipped = s.sections
    .filter(e => e.skip && !e.other_side)
    .map(e => e.number.reinterpret_as_int())
  let kept = []
  for i, place in places {
    if !skipped.contains(i + 1) {
      kept.push((i + 1, place.0, place.1))
    }
  }
  if kept.is_empty() && !places.is_empty() {
    picks_refused("every spot is left out: untick one in Instances to skip")
  }
  let named = []
  for p in [..points, ..area] {
    if !named.contains(p.part) {
      named.push(p.part)
    }
  }
  let below = named.any(i => i != top)
  let d = size_named(s, "d")
  let heat = heat_of(s)
  if !(heat is Projection) {
    for one in kept {
      if round_bar(body, one.1, one.2) is Some(radius) {
        refuse(
          "the spot is on a round bar of radius \{fixed(radius, 2)} mm, not a sheet: a spot joins flat or curved sheets; join round bars with a fillet or a flare groove weld",
        )
      }
    }
  }
  if heat is Projection {
    return projections(kept, top, named, below, parts, d)
  }
  let made : Making = { beads: [], notices: [], }
  let orders : Array[(Int32, Array[Int32])] = []
  let mut alone = 0
  let mut thinnest : Double? = None
  for one in kept {
    let (number, face, at) = one
    let order = spot_stack(top, face, named, at, parts)
    let lone = order.length() < 2
    let mark_only = !body.flat(face) || lone
    // the sheets found by the line, and the nearest one alone where they don't take it
    let mut found : Result[(SpotSite, Bool), SpotWhy] = Err(
      Other(
        "the weld's picks do not say where it goes: no sheet found under the spot: pick a face of the sheet below too",
      ),
    )
    let mut order = order
    if !lone {
      let tries = if !below && order.length() > 2 {
        [order, order[:2].to_owned()]
      } else {
        [order]
      }
      for sheets in tries {
        let bodies = sheets.map(i => parts[i])
        found = if heat is Resistance {
          match resistance_site(bodies, face, at, d) {
            Ok((site, false)) if !below && apart_past_second(site.faults) =>
              Err(
                Other(
                  "the weld's picks do not say where it goes: a sheet found under the spot lies apart from the stack",
                ),
              )
            other => other
          }
        } else {
          flat_site(bodies, face, at, d, true).map(site => (site, false))
        }
        order = sheets
        if found is Ok(_) {
          break
        }
      }
    }
    let as_mark = () => made.beads.push(spot_mark(body, face, at, d))
    let (site, on_faces) = match found {
      Ok(found) => found
      Err(_) if mark_only => {
        as_mark()
        if lone {
          alone += 1
        }
        continue
      }
      Err(why) => refuse(why.text())
    }
    orders.push((number, order))
    let bodies = order.map(i => parts[i])
    if heat is Fusion(tapered~) {
      made.beads.append(fusion_spot(site, d, tapered))
      if mark_below(body, face, at, bodies, d) is Some(mark) {
        made.beads.push(mark)
      }
      continue
    }
    if thinnest is None {
      thinnest = Some(
        site.sheets.fold(init=@double.infinity, (t, x) => t.min(x.thickness())),
      )
    }
    let style = SpotStyle::of(s.spot_look).within(d, site.room)
    match site.laid(bodies, on_faces, d, style) {
      Ok(pieces) => made.beads.append(pieces)
      Err(_) if mark_only => as_mark()
      Err(why) => refuse(why.text())
    }
    made.notices.append(site.faults.map(f => fit_up(f, order, parts)))
  }
  if row is Some(row) && heat is Resistance {
    made.notices.append(row_notices(row, d, thinnest))
  }
  if made.beads.is_empty() {
    picks_refused("a spot weld needs a place on the top sheet in `point`")
  }
  made.notices.append(stacks_differ(orders, parts))
  if alone > 0 {
    made.notices.push(SpotJoinsNothing(alone))
  }
  made
}

///|
/// The bodies of a spot on its site: on the faces themselves, or on a stack as it was found.
fn SpotSite::laid(
  self : SpotSite,
  sheets : Array[Part],
  on_faces : Bool,
  d : Double,
  style : SpotStyle,
) -> Result[Array[Part], SpotWhy] raise Refusal {
  if on_faces && self.leans(sheets) {
    return curved_pieces(sheets, self, d, style)
  }
  let layout = SpotLayout::of(
    self.frame.at,
    self.sheets.map(x => x.thickness()),
    if on_faces {
      []
    } else {
      self.gaps
    },
    d,
    style,
  )
  Ok(layout.pieces(self.frame, if on_faces { None } else { self.tilted }))
}

///|
/// A projection weld: each place a round projection pressed into the picked sheet. Ported from
/// `crates/feature-weld/src/weld_projection.rs`.
fn projections(
  places : Array[(Int32, Int32, Vec3)],
  top : Int32,
  named : Array[Int32],
  below : Bool,
  parts : Array[Part],
  d : Double,
) -> Making raise Refusal {
  guard places is [(_, face, first), ..] else {
    picks_refused("a projection weld needs its projections picked")
  }
  if places.any(p => p.1 != face) {
    picks_refused("a projection weld's projections are picked on one face")
  }
  let mut order = spot_stack(top, face, named, first, parts)
  let mut found = projections_on(
    order.map(i => parts[i]),
    face,
    places.map(p => p.2),
    d,
  )
  if !below && order.length() > 2 && found.any(f => apart_past_second(f.1)) {
    order = order[:2].to_owned()
    found = projections_on(
      order.map(i => parts[i]),
      face,
      places.map(p => p.2),
      d,
    )
  }
  let made : Making = { beads: [], notices: [], }
  for i, one in found {
    made.beads.append(one.0)
    made.notices.append(one.1.map(f => fit_up(f, order, parts, projection=i)))
  }
  let sheets = order.map(i => parts[i])
  for place in places {
    if mark_below(parts[top], face, place.2, sheets, d) is Some(mark) {
      made.beads.push(mark)
    }
  }
  made
}

///|
/// The bodies of round projections at `places` on `face` of the first sheet, and what is off in
/// the stack under each.
fn projections_on(
  sheets : Array[Part],
  face : Int32,
  places : Array[Vec3],
  d : Double,
) -> Array[(Array[Part], Array[SpotFault])] raise Refusal {
  let checked = (i : Int32, result : Result[SpotSite, SpotWhy]) => {
    match result {
      Ok(site) => site
      Err(why) => refuse("projection \{i}: \{why.text()}")
    }
  }
  if sheets.length() < 2 {
    refuse("projection 0: fewer than two sheets")
  }
  let sites : Array[SpotSite] = []
  let same = (i : Int32, site : SpotSite) => {
    if sites.get(0) is Some(first) &&
      !(first.sheets.length() == site.sheets.length() &&
      first.sheets
      .iter()
      .zip(site.sheets.iter())
      .all(p => {
        p.0.sheet == p.1.sheet &&
        p.0.near.face == p.1.near.face &&
        p.0.far.face == p.1.far.face
      })) {
      refuse("projection \{i} lies on other sheets or faces than the first")
    }
    sites.push(site)
  }
  // on flat sheets as they are; where nothing is off, or one is curved, on the faces themselves
  let mut as_found = true
  for i, at in places {
    match flat_site(sheets, face, at, d, false) {
      Err(NotFlat(_)) => {
        as_found = false
        break
      }
      found => same(i, checked(i, found))
    }
  }
  let on_faces = !as_found || sites.all(s => s.faults.is_empty())
  if on_faces {
    sites.clear()
    for i, at in places {
      let found = match curved_site(sheets, face, at, d) {
        Err(Apart(_) | Pressed(_)) as found if !as_found =>
          match apart_on_curved(sheets, face, at) {
            Some(why) => Err(why)
            None => found
          }
        found => found
      }
      same(i, checked(i, found))
    }
  }
  let out = []
  for i, site in sites {
    let style = SpotStyle::of("dimple").within(d, site.room)
    match site.laid(sheets, on_faces, d, style) {
      Ok(pieces) => out.push((pieces, if on_faces { [] } else { site.faults }))
      Err(why) => refuse("projection \{i}: \{why.text()}")
    }
  }
  out
}

///|
/// Whether a face the spot crosses is curved, or leans.
fn SpotSite::leans(self : SpotSite, sheets : Array[Part]) -> Bool raise Refusal {
  for one in self.sheets {
    for hit in [one.near, one.far] {
      let part = sheets[one.sheet]
      if !part.flat(hit.face) ||
        length(cross(part.normal(hit.face, hit.point), self.frame.normal)) >
        1.0e-7 {
        return true
      }
    }
  }
  false
}

///|
/// The faces `p` lies on, within a touch.
pub fn Part::faces_touched(self : Part, p : Vec3) -> Array[Int32] raise Refusal {
  let out = []
  if !self.beyond(p, TOUCH) {
    for i, d in self.distances(p) {
      if d <= TOUCH {
        out.push(i)
      }
    }
  }
  out
}

///|
/// The way into the part at `p` on a face.
pub fn Part::inward(self : Part, face : Int32, p : Vec3) -> Vec3 raise Refusal {
  -self.normal(face, p)
}

///|
/// The face a spot's line from `p` meets first, going `inward`, where it meets it and how far down;
/// `None` past the reach of a stack.
pub fn Part::under_spot(
  self : Part,
  p : Vec3,
  inward : Vec3,
) -> (Int32, Vec3, Double)? raise Refusal {
  if self.beyond(p, STACK_REACH + 1.0) {
    return None
  }
  match self.hits_from(p, inward) {
    [first, ..] if first.distance <= STACK_REACH =>
      Some((first.face, first.point, first.distance))
    _ => None
  }
}
