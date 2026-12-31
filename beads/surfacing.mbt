// Surfacing welds: layers laid on faces of a part, the last one's edges rounded, or laid as rows
// of beads. Ported from `crates/feature-weld/src/weld_surfacing.rs`.

///|
/// How much of a row of beads the next one covers where the weld doesn't say.
const ROW_OVERLAP = 0.5

///|
const MOST_ROWS = 10000.0

///|
priv struct Rows {
  width : Double
  overlap : Double
}

///|
fn build_surfacing(
  s : @weld.Settings,
  parts : Array[Part],
) -> Making raise Refusal {
  let area = picked(s, "area", parts).filter(p => !p.edge)
  guard parts_in(area) is [part] else {
    picks_refused("a surfacing weld needs face picks on one part in `area`")
  }
  let points = area.map(p => {
    match p.at {
      Some(q) => q
      None => picks_refused("a pick needs the point picked on it")
    }
  })
  let rows : Rows? = s.size
    .get("w")
    .map(width => {
      let overlap = match s.overlap {
        Some(o) => o / width
        None => ROW_OVERLAP
      }
      { width, overlap, }
    })
  guard s.size.get("t") is Some(thickness) else {
    refuse("the weld has no size t")
  }
  let layers = match s.size.get("n") {
    Some(n) if n.is_finite() && n >= 1.5 =>
      n.round().min(MOST_LAYERS.to_double()).to_int()
    _ => 1
  }
  let (beads, notices) = surfacing(
    parts[part],
    points,
    thickness,
    layers,
    true,
    rows,
  )
  { beads, notices, }
}

///|
/// Layers `t` thick each on the faces of a part at these points, away from its material.
fn surfacing(
  part : Part,
  points : Array[Vec3],
  t : Double,
  layers : Int32,
  rounded : Bool,
  rows : Rows?,
) -> (Array[Part], Array[Notice]) raise Refusal {
  let positive = (x : Double) => x.is_finite() && x > 0.0
  if points.is_empty() {
    refuse("no picked face, or a point that is not finite")
  }
  if !positive(t) || layers < 1 {
    refuse(
      "a layer thickness that is not finite and positive, or a layer count not from 1 to 100",
    )
  }
  if rows is Some(r) &&
    !(positive(r.width) && r.overlap >= 0.0 && r.overlap < 1.0) {
    refuse(
      "a bead width that is not finite and positive, or an overlap not from 0 up to below 1",
    )
  }
  if rows is Some(_) && points.length() > 1 {
    refuse(
      "bead rows are laid on one face at a time: pick one face, or use a smooth layer",
    )
  }
  let faces = points.map(p => part.nearest_face(p))
  let sheet = made(() => {
    @surfaces.open_sheet(part.brep, f => {
      if faces.contains(f) {
        Some({ origins: [], change: Kept, })
      } else {
        None
      }
    }).body
  })
  let total = t * layers.to_double()
  let bore = part.narrowest_bore(faces, points)
  let outer = layer_on(sheet, bore, total)
  let notices = []
  let beads = []
  let mut below : Part? = None
  for k in 1..<=layers {
    let last = k == layers
    let reach = if last {
      outer
    } else {
      layer_on(sheet, bore, t * k.to_double())
    }
    if last && rows is Some(rows) {
      beads.push(bead_rows(part, faces[0], points[0], sheet, t, k, rows))
      break
    }
    let shaped = if last && rounded {
      match rounded_layer(part, reach, t, total) {
        Ok(b) => b
        Err(why) => {
          notices.push(EdgesSquare(why))
          reach
        }
      }
    } else {
      reach
    }
    beads.push(
      match below {
        None => shaped
        Some(b) =>
          match combined(shaped, b, Difference) {
            Some(layer) => layer
            None => refuse("a surfacing layer left empty")
          }
      },
    )
    below = Some(reach)
  }
  (beads, notices)
}

///|
fn Part::nearest_face(self : Part, p : Vec3) -> Int32 raise Refusal {
  let all = self.distances(p)
  let mut best = 0
  for f, d in all {
    if d < all[best] {
      best = f
    }
  }
  best
}

///|
/// The radius of the narrowest bore or hollow among these faces; infinite for none.
fn Part::narrowest_bore(
  self : Part,
  faces : Array[Int32],
  points : Array[Vec3],
) -> Double raise Refusal {
  let mut least = @double.infinity
  for i, f in faces {
    if self.brep.faces[f].surface
      is (Cylinder(radius~, ..) | Sphere(radius~, ..) | BallPatch(radius~, ..)) &&
      Skin::of(self, f, points[i]).form
      is (Bent(full=false, ..) | Ball(full=false, ..)) {
      least = least.min(radius)
    }
  }
  least
}

///|
/// The sheet thickened by `d` the way it faces; its narrowest bore is `bore` in radius.
fn layer_on(
  sheet : @brep.Brep,
  bore : Double,
  d : Double,
) -> Part raise Refusal {
  let thick = (d : Double) => {
    if d >= bore {
      raise Refused("")
    }
    @surfaces.thicken(sheet, d, false).body catch {
      NotCovered(why) => uncovered("a surfacing weld on \{why}")
      _ => raise Refused("")
    }
  }
  let body = thick(d) catch {
    Refused(_) => {
      // the thickest that builds, by halving
      let mut built = 0.0
      let mut refused = d
      for _ in 0..<12 {
        let mid = (built + refused) / 2.0
        let fits = try thick(mid) catch {
          Refused(_) => false
          e => raise e
        } noraise {
          _ => true
        }
        if fits {
          built = mid
        } else {
          refused = mid
        }
      }
      if built == 0.0 {
        uncovered("a surfacing weld on these faces")
      }
      refuse(
        "layers this thick close up on the picked faces; at most \{shown((built * 100.0).floor() / 100.0)} mm in all fits",
      )
    }
    e => raise e
  }
  Part::new("", body)
}

///|
/// `x` with three digits after the point.
fn thousandths(x : Double) -> String {
  let whole = (x.abs() * 1000.0).round().to_int64()
  let sign = if x < 0.0 { "-" } else { "" }
  "\{sign}\{whole / 1000L}.\{(whole % 1000L).to_string().pad_start(3, '0')}"
}

///|
/// Whether the edge with this middle is a smooth one, with no sharp one as near.
fn Part::smooth_at(self : Part, middle : Vec3) -> Bool raise Refusal {
  let mut found = false
  for i, e in self.edges() {
    let (faces, _) = e
    guard faces is [f, .. rest] && self.edge_distance(i, middle) <= ON_FACE else {
      continue
    }
    let smooth = match rest {
      [g] if g != f => {
        let (n, m) = (self.normal(f, middle), self.normal(g, middle))
        dot(n, m) > 0.0 && length(cross(n, m)) <= SMOOTH
      }
      _ => true
    }
    if !smooth {
      return false
    }
    found = true
  }
  found
}

///|
/// Faces that turn less than this at an edge (the sine of half a degree) meet smoothly there.
const SMOOTH = 0.00872654

///|
/// The layer with its edges away from the part rounded with radius `t`, or why it can't be.
fn rounded_layer(
  part : Part,
  layer : Part,
  t : Double,
  total : Double,
) -> Result[Part, String] raise Refusal {
  let away = []
  for i in 0..<layer.brep.edges.length() {
    let middle = layer.edge_middle(i)
    // one that stands on the part has its middle half as far off
    if part.distance(middle, 2.0 * total) > 0.99 * total {
      away.push(middle)
    }
  }
  if away.is_empty() {
    return Ok(layer)
  }
  for middle in away {
    if layer.smooth_at(middle) {
      let at = [middle.x, middle.y, middle.z].map(thousandths).join(", ")
      return Err(
        "invalid input: the edge at (\{at}) is smooth: its faces meet tangentially, so there is nothing to round",
      )
    }
  }
  let body = made(() => {
    Ok(@dress.fillet(layer.brep, @dress.EdgePicks::at(away), t).body) catch {
      @dress.DressError::Refused(why) => Err(why)
      @dress.DressError::NotCovered(why) =>
        uncovered("the rounded edges of a surfacing weld (\{why})")
      e => raise e
    }
  })
  body.map(b => Part::new("", b))
}

///|
/// The last layer as rows of beads on a flat face, each a segment of a circle `t` high, within the
/// smooth layer's outline.
fn bead_rows(
  part : Part,
  face : Int32,
  point : Vec3,
  sheet : @brep.Brep,
  t : Double,
  layers : Int32,
  rows : Rows,
) -> Part raise Refusal {
  if !part.flat(face) {
    refuse(
      "bead rows on a face that is not flat are not built yet: use a smooth layer there",
    )
  }
  let n = part.normal(face, point)
  let base = t * (layers - 1).to_double()
  // along the face's longest straight edge
  let mut longest : (Double, Vec3)? = None
  for e in part.brep.edges {
    if e.uses.filter(u => u.face == face).length() == 1 &&
      e.curve is Line(start~, end~) {
      let (a, b) = e.interval
      let l = (b - a) * length(end - start)
      if longest is None || (longest is Some(was) && l >= was.0) {
        longest = Some((l, end - start))
      }
    }
  }
  guard longest is Some((_, along)) && across(along, n) is Some(a) else {
    refuse(
      "the face has no straight edge for the bead rows to run along: give their direction",
    )
  }
  let s = cross(n, a)
  let flat = @double.infinity
  let room = layer_on(sheet, flat, t * (layers + 1).to_double())
  let (lo, hi) = layer_on(sheet, flat, t * layers.to_double()).bounds()
  let o = point + n.scale(base)
  let span = (d : Vec3) => {
    let mut from = @double.infinity
    let mut to = @double.neg_infinity
    for x in [lo.x, hi.x] {
      for y in [lo.y, hi.y] {
        for z in [lo.z, hi.z] {
          let v = dot(vec3(x, y, z) - o, d)
          from = from.min(v)
          to = to.max(v)
        }
      }
    }
    (from, to)
  }
  let (a0, a1) = span(a)
  let (s0, s1) = span(s)
  let w = rows.width
  let pitch = w * (1.0 - rows.overlap)
  let count = ((s1 - s0) / pitch).ceil() + 1.0
  if !count.is_finite() || count > MOST_ROWS {
    refuse("bead rows so narrow that the face has too many")
  }
  // a segment of a circle through both ends of the row's width and its height
  let r = dish_radius(w / 2.0, t)
  let half = @det.atan2(w / 2.0, r - t)
  let mut all : Part? = None
  for i in 0..<count.to_int() {
    let mid = s0 + i.to_double() * pitch
    // drawn across the row: x along s, y out of the face
    let frame : Plane = { origin: o, x: s, y: n, }
    let region : Region2 = {
      outer: {
        segs: [
          Line(a={ x: mid - w / 2.0, y: 0.0, }, b={ x: mid + w / 2.0, y: 0.0, }),
          Arc(
            center={ x: mid, y: t - r, },
            radius=r,
            start=PI / 2.0 - half,
            sweep=2.0 * half,
          ),
        ],
      },
      holes: [],
    }
    let bead = extruded(frame, region, a0 - 1.0, a1 + 1.0)
    all = Some(
      match all {
        None => bead
        Some(b) =>
          match combined(b, bead, Union) {
            Some(both) => both
            None => refuse("bead rows left empty")
          }
      },
    )
  }
  guard all is Some(all) && combined(all, room, Intersection) is Some(rows) else {
    refuse("bead rows left empty")
  }
  rows
}
