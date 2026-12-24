// Ported from solidcore-sweep sweep/loft_rails.rs (`Loft::new`, `anchor_rail_to_curves`,
// `Loft::station`, `skin_and_certify`) and `section_planes` of
// crates/kernel-solidcore/src/loft_rails.rs: a surface loft of open sections along three or more
// guide rails. The stations are warped and the skin is measured against the rails as in
// manyrails.mbt.

///|
/// An open section with its curves on the skin's knots and the plane the rails cross it in,
/// `None` for one in space: they meet it where they come nearest its curves.
priv struct OpenSection {
  plane : (@values.Vec3, @values.Vec3)?
  curves : Array[@nurbs.CurveN]
}

///|
/// The direction of the line all of `points` lie on, if there is one.
fn line_along(points : Array[@values.Vec3], tol : Double) -> @values.Vec3? {
  guard points.get(0) is Some(a) else { return None }
  let mut far = a
  for p in points {
    if distance(p, a) >= distance(far, a) {
      far = p
    }
  }
  guard @geom.vector_unit(far - a) is Some(d) else { return None }
  if points.iter().all(p => (p - a - d.scale((p - a).dot(d))).len() <= tol) {
    Some(d)
  } else {
    None
  }
}

///|
/// The planes the rails cross the sections in. A section along one line lies in every plane
/// through it: it takes the one facing most nearly as the nearest curved section does, or along
/// the loft when all are straight.
fn crossing_planes(
  sections : Array[Array[@nurbs.CurveN]],
  drawn : Array[(@values.Vec3, @values.Vec3)?],
) -> Array[(@values.Vec3, @values.Vec3)?] raise LoftError {
  let tol = fmax(sections_size(sections) * 1.0e-4, 1.0e-6)
  let lines = sections.map(s => {
    line_along(s.map(c => c.ctrl.map(space_point)).flatten(), tol)
  })
  let middles = sections.map(length_centroid)
  let count = sections.length()
  let out : Array[(@values.Vec3, @values.Vec3)?] = []
  for i, plane in drawn {
    guard plane is Some(_) && lines[i] is Some(d) else {
      out.push(plane)
      continue
    }
    let facing : Array[@values.Vec3] = []
    for k in 1..<count {
      let near = [i - k, i + k]
        .iter()
        .find_first(j => {
          j >= 0 && j < count && lines[j] is None && drawn[j] is Some(_)
        })
      if near is Some(j) && drawn[j] is Some((_, n)) {
        facing.push(n)
        break
      }
    }
    facing.push(
      if i + 1 < count {
        middles[i + 1] - middles[i]
      } else {
        middles[i] - middles[i - 1]
      },
    )
    let mut found = plane
    for r in facing {
      if @geom.vector_unit(r) is Some(r) {
        let n = r - d.scale(r.dot(d))
        if n.len() > 1.0e-6 && @geom.vector_unit(n) is Some(n) {
          found = Some((middles[i], n))
          break
        }
      }
    }
    out.push(found)
  }
  out
}

///|
/// Where the rail comes nearest the curves: its place along the rail and the point there, the
/// place on the curves, their point, and how far apart they are.
fn nearest_to_rail(
  rail : Array[@values.Vec3],
  curves : Array[@nurbs.CurveN],
) -> ((Double, @values.Vec3), Double, @values.Vec3, Double) raise LoftError {
  let golden = 0.6180339887498949
  let mut best = ((0.0, rail[0]), 0.0, rail[0], @double.infinity)
  for i in 1..<rail.length() {
    let (a, b) = (rail[i - 1], rail[i])
    let consider = (t : Double) => {
      let p = lerp3(a, b, t)
      let (g, on, d) = nearest_on(curves, p)
      if d < best.3 {
        best = (((i - 1).to_double() + t, p), g, on, d)
      }
      (on, d)
    }
    let mut lo = 0.0
    let mut hi = 1.0
    for _ in 0..<48 {
      let x = hi - golden * (hi - lo)
      let y = lo + golden * (hi - lo)
      if consider(x).1 < consider(y).1 {
        hi = y
      } else {
        lo = x
      }
    }
    // the search halts at rounding: the foot of the curves' own point is closer
    let mut on = consider(0.5 * (lo + hi)).0
    for _ in 0..<4 {
      on = consider(clamp((on - a).dot(b - a) / (b - a).dot(b - a), 0.0, 1.0)).0
    }
    ignore(consider(0.0))
    ignore(consider(1.0))
  }
  best
}

///|
/// The skin through the open sections along three or more rails, and its rows. Its faces have
/// no names: the rows' curves have no numbers.
fn open_rail_skin(
  through : Array[Section],
  drawn : Array[(@values.Vec3, @values.Vec3)?],
  rails : Array[Array[@values.Vec3]],
  leaning : Bool,
  measured : Bool,
) -> (Array[Section], Skin) raise LoftError {
  let given = unified_rows(through.map(s => at(s.loops, 0).map(r => r.curve)))
  let count = given.length()
  let n = at(given, 0).length()
  if n * count > 1000 {
    raise Unsupported("a loft along guide rails through more than 1000 curves")
  }
  for s in given {
    for k, c in s {
      if !curves_pair(given[0][k], c) {
        raise Unsupported(
          "a loft along three or more guide rails between lines and arcs, or arcs of unlike angles",
        )
      }
    }
  }
  let planes = crossing_planes(given, drawn)
  let ways : Array[Array[@values.Vec3]] = []
  for r in rails {
    ways.push(cleaned(r))
  }
  let size = sections_size(given)
  let tol = fmax(size * 1.0e-4, 1.0e-6)
  let sections : Array[OpenSection] = planes.map(plane => { plane, curves: [], })
  let spans = if ways.length() > WARP_SPANS {
    ways.length()
  } else {
    WARP_SPANS
  }
  for k in 0..<n {
    for s, c in refine_column(given.map(s => s[k]), spans) {
      sections[s].curves.push(c)
    }
  }
  let along = [0.0]
  for i in 1..<count {
    let mut step = 0.0
    for k in 0..<n {
      step = step +
        distance(
          space_point(sections[i - 1].curves[k].ctrl[0]),
          space_point(sections[i].curves[k].ctrl[0]),
        )
    }
    along.push(along[i - 1] + step / n.to_double())
  }
  let total = along[count - 1]
  for i in 1..<count {
    if !(total > 1.0e-9) || !(along[i] - along[i - 1] > 1.0e-9 * total) {
      raise Invalid("two loft sections sit on top of each other")
    }
  }
  let along = along.map(u => u / total)
  let across = across_points(
    sections.map(s => s.curves.map(c => c.ctrl.map(space_point))),
    along,
  )
  let plain = (v : Double) => {
    let points = across(v)
    sections[0].curves.mapi((k, c) => with_points(c, points[k]))
  }
  // Where each rail meets each section: the place, the nudge onto it, and the crossing.
  let anchors : Array[Array[(Double, @values.Vec3, (Double, @values.Vec3))]] = []
  for r in ways {
    let row : Array[(Double, @values.Vec3, (Double, @values.Vec3))] = []
    for s in sections {
      match s.plane {
        Some((origin, normal)) => {
          let hit = only_crossing(r, origin, normal)
          let (g, on, d) = nearest_on(s.curves, hit.1)
          if d > tol {
            raise Invalid(
              "a guide rail crosses a section's plane away from its curves: a rail has to pass through every section",
            )
          }
          row.push((g, on - hit.1, hit))
        }
        None => {
          let (hit, g, on, d) = nearest_to_rail(r, s.curves)
          if d > tol {
            raise Invalid("a guide rail does not pass through every section")
          }
          row.push((g, on - hit.1, hit))
        }
      }
    }
    if sections.iter().any(s => s.plane is None) {
      let mut on_ = true
      let mut back = true
      for i in 1..<count {
        on_ = on_ && row[i - 1].2.0 < row[i].2.0
        back = back && row[i - 1].2.0 > row[i].2.0
      }
      if !on_ && !back {
        raise Invalid(
          "a guide rail turns back between sections: it has to run on from one section to the next",
        )
      }
    }
    for other in anchors {
      for s, a in row {
        if (a.0 - other[s].0).abs() <= 1.0e-9 {
          raise Invalid("the guide rails meet a section at the same point")
        }
      }
    }
    anchors.push(row)
  }
  // the sections' normals; one in space takes the plain loft's direction there
  let normals : Array[@values.Vec3] = []
  for i, s in sections {
    let normal = match s.plane {
      Some((_, n)) => n
      None => {
        let h = 1.0e-4
        let d = length_centroid(plain(fmin(along[i] + h, 1.0))) -
          length_centroid(plain(fmax(along[i] - h, 0.0)))
        guard @geom.vector_unit(d) is Some(d) else {
          raise Invalid("two loft sections sit on top of each other")
        }
        d
      }
    }
    normals.push(
      match normals.last() {
        Some(before) if normal.dot(before) < 0.0 => normal.scale(-1.0)
        _ => normal
      },
    )
  }
  let wires : Array[Wire] = []
  for s, section in sections {
    let last = s + 1 == count
    wires.push({
      span: if last {
        s - 1
      } else {
        s
      },
      f: if last {
        1.0
      } else {
        0.0
      },
      section: Some(s),
      curves: section.curves,
      hits: anchors.map(a => a[s].2),
    })
  }
  let mut pending = Array::makei(count - 1, i => (i, 0.5))
  let mut wires = wires
  while true {
    if wires.length() + pending.length() > MANY_MAX_WIRES {
      raise Unsupported(
        "a loft that \{wires.length()} sections and stations do not keep on its guide rails",
      )
    }
    for x in pending {
      let (i, f) = x
      let here = plain(along[i] + f * (along[i + 1] - along[i]))
      guard @geom.vector_unit(lerp3(normals[i], normals[i + 1], f))
        is Some(normal) else {
        raise Invalid("section planes turning through each other")
      }
      let gs : Array[Double] = []
      let pairs : Array[(@values.Vec3, @values.Vec3)] = []
      let hits : Array[(Double, @values.Vec3)] = []
      for r, rail in ways {
        let (a, b) = (anchors[r][i], anchors[r][i + 1])
        let g = clamp(a.0 + f * (b.0 - a.0), 0.0, n.to_double())
        let anchor = place_point(here, g)
        let hit = only_crossing(rail, anchor, normal)
        gs.push(g)
        pairs.push((anchor, hit.1 + a.1.scale(1.0 - f) + b.1.scale(f)))
        hits.push(hit)
      }
      wires.push({
        span: i,
        f,
        section: None,
        curves: warp_station(here, gs, pairs, normal, size, leaning),
        hits,
      })
    }
    wires = stable_sort(wires, (a, b) => {
      if a.span != b.span {
        a.span - b.span
      } else {
        total_cmp(a.f, b.f)
      }
    })
    let rows : Array[Section] = []
    for w in wires {
      rows.push({
        origin: length_centroid(w.curves),
        normal: v3(0.0, 0.0, 0.0),
        loops: [w.curves.map(c => { curve: of_curve_n(c), numbers: [], })],
      })
    }
    let layer : Array[SectionCurve] = []
    for s in rows {
      layer.push(joined_runs(at(s.loops, 0)))
    }
    let curves = compatible(layer)
    let params = chord_params(curves, measured)
    let skin = skin_through(curves, 3, params, None, None).refined()
    let straying = straying_rows(skin, params, wires, ways, tol, open=true)
    if straying.is_empty() {
      return (rows, skin)
    }
    pending = straying.map(j => {
      let (a, b) = (wires[j], wires[j + 1])
      if a.span == b.span {
        (a.span, 0.5 * (a.f + b.f))
      } else {
        (a.span, 0.5 * (a.f + 1.0))
      }
    })
  }
  raise Failed("loft rails: stations")
}
