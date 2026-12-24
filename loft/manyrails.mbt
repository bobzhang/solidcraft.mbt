// Ported from solidcore-sweep sweep/loft_rails.rs (`Loft::new`, `Loft::station`,
// `skin_and_certify`, `skin_of`) and sweep/stations.rs (`rail_crossing`): a loft along three or
// more guide rails. A station stands at each span's middle, warped onto the rails, and more are
// added in the middle between two rows while the skin strays from a rail there.
//
// The original proves a bound on how far the skin strays between two rows (nurbs/certificate.rs,
// `span_bound`). It takes the rail and the straight line between the two rows' points in the
// skin's parameters, both cut at every knot of the skin and point of the rail, and adds a station
// where the two are further apart than the tolerance at a cut, or where the rail is further from
// the skin than that between two cuts; everywhere else its bound comes within the tolerance as it
// halves the pieces. Here these distances are measured instead; a loft for which one comes near
// the tolerance, so that the two could decide differently, is refused.

///|
/// The most rows, sections and stations together.
const MANY_MAX_WIRES : Int32 = 257

///|
/// How near the tolerance (as a share of it) a measured distance may come.
const NEAR_TOLERANCE : Double = 0.002

///|
/// A row of a loft along many rails: a section (`f` 0, or 1 for the last) or the station `f` of
/// the way across the span after section `span`, and where each rail crosses it, with how far
/// along the rail (segment index plus fraction) that is.
priv struct Wire {
  span : Int32
  f : Double
  section : Int32?
  curves : Array[@nurbs.CurveN]
  hits : Array[(Double, @values.Vec3)]
}

///|
/// Where the rail crosses the plane through `p` square to `t`: exactly once, or it is refused.
fn only_crossing(
  rail : Array[@values.Vec3],
  p : @values.Vec3,
  t : @values.Vec3,
) -> (Double, @values.Vec3) raise LoftError {
  let last = rail.length() - 1
  let heights = rail.mapi((i, x) => {
    let d = (x.x - p.x) * t.x + (x.y - p.y) * t.y + (x.z - p.z) * t.z
    let size = (x.x.abs() + p.x.abs()) * t.x.abs() +
      (x.y.abs() + p.y.abs()) * t.y.abs() +
      (x.z.abs() + p.z.abs()) * t.z.abs()
    if d.abs() <= 6.0e-16 * size ||
      ((i == 0 || i == last) && d.abs() <= 1.0e-9 * (1.0 + x.len())) {
      0.0
    } else {
      d
    }
  })
  let mut found : (Double, @values.Vec3)? = None
  let add = (x : (Double, @values.Vec3)) => {
    if found is Some(_) {
      raise Invalid(
        "a guide rail that crosses a station's plane more than once",
      )
    }
    found = Some(x)
  }
  for i, h in heights {
    if h == 0.0 {
      if i < last && heights[i + 1] == 0.0 {
        raise Invalid("a guide rail lying in a station's plane")
      }
      add((i.to_double(), rail[i]))
    } else if i < last &&
      heights[i + 1] != 0.0 &&
      (h < 0.0) != (heights[i + 1] < 0.0) {
      let s = h / (h - heights[i + 1])
      add((i.to_double() + s, lerp3(rail[i], rail[i + 1], s)))
    }
  }
  match found {
    None =>
      raise Invalid(
        "a guide rail that does not reach a station's plane: it must run the path's length",
      )
    Some(x) => {
      if heights[0] * heights[last] > 0.0 {
        raise Invalid(
          "a guide rail touching a station's plane without crossing it",
        )
      }
      x
    }
  }
}

///|
/// A row's middle, its plane's normal on the side it runs counter-clockwise round, and how far
/// its curves stand off that plane.
fn row_frame(
  curves : Array[@nurbs.CurveN],
) -> (@values.Vec3, @values.Vec3, Double) raise LoftError {
  let origin = length_centroid(curves)
  let pts : Array[@values.Vec3] = []
  for c in curves {
    for j in 0..<64 {
      pts.push(point_along(c, j.to_double() / 64.0))
    }
  }
  let mut area = v3(0.0, 0.0, 0.0)
  for i in 0..<pts.length() {
    area = area + (pts[i] - origin).cross(pts[(i + 1) % pts.length()] - origin)
  }
  guard @geom.vector_unit(area) is Some(normal) else {
    raise Failed("loft rails: a station with no area")
  }
  let mut off = 0.0
  for p in pts {
    off = fmax(off, normal.dot(p - origin).abs())
  }
  (origin, normal, off)
}

///|
/// The nearest point of the piece of a skin to `q`, from the guess `(u, v)`: how far it is and
/// its parameters.
/// `round` says that the piece closes on itself along `v`.
fn distance_to_piece(
  surface : @nurbs.NurbsSurface,
  round : Bool,
  q : @values.Vec3,
  guess : (Double, Double),
) -> (Double, Double, Double) raise LoftError {
  let ((u0, u1), (v0, v1)) = surface.domain()
  let place = (v : Double) => {
    if round {
      v0 + rem_euclid(v - v0, v1 - v0)
    } else {
      clamp(v, v0, v1)
    }
  }
  let mut u = clamp(guess.0, u0, u1)
  let mut v = place(guess.1)
  let mut best = (@double.infinity, u, v)
  for _ in 0..<60 {
    guard surface.derivs((u, v)) is Some((p, du, dv)) else {
      raise Failed("loft rails: the skin")
    }
    let r = p - q
    let d = r.len()
    if d < best.0 {
      best = (d, u, v)
    }
    let (a, b, c) = (du.dot(du), du.dot(dv), dv.dot(dv))
    let (g, h) = (-du.dot(r), -dv.dot(r))
    let det = a * c - b * b
    if !(det > 1.0e-18 * a * c) {
      break
    }
    let mut nu = u + (g * c - h * b) / det
    let mut nv = v + (h * a - g * b) / det
    if !round && (nv < v0 || nv > v1) {
      nv = clamp(nv, v0, v1)
      nu = u + (g - b * (nv - v)) / a
    }
    if nu < u0 || nu > u1 {
      nu = clamp(nu, u0, u1)
      nv = v + (h - b * (nu - u)) / c
    }
    let nv = place(nv)
    let step = (nu - u).abs() / (u1 - u0) + (nv - v).abs() / (v1 - v0)
    u = nu
    v = nv
    if step < 1.0e-13 {
      break
    }
  }
  best
}

///|
/// Which rows the skin strays from a rail after by more than `tol` (up to the next row).
/// `params` are the rows' places on the skin.
fn straying_rows(
  skin : Skin,
  params : Array[Double],
  wires : Array[Wire],
  rails : Array[Array[@values.Vec3]],
  tol : Double,
  open~ : Bool = false,
) -> Array[Int32] raise LoftError {
  let pieces = skin.pieces([])
  let round = pieces.length() == 1 && !open
  let surfaces : Array[@nurbs.NurbsSurface] = []
  for p in pieces {
    surfaces.push(
      @nurbs.NurbsSurface::from_homogeneous(
        (p.u_degree, p.v_degree),
        (p.u_knots, p.v_knots),
        p.transposed().rows.flatten(),
      ) catch {
        _ => raise Failed("loft rails: the skin")
      },
    )
  }
  let strays = Array::make(wires.length(), false)
  let unsure = Array::make(wires.length(), false)
  for r, rail in rails {
    // each row's rail point found on every piece: how far it is and its parameters there
    let feet : Array[Array[(Double, Double, Double)]] = []
    for j, w in wires {
      let row : Array[(Double, Double, Double)] = []
      for i, p in pieces {
        let lo = at(p.v_knots, 0)
        let hi = at(p.v_knots, p.v_knots.length() - 1)
        let q = w.hits[r].1
        let (f, _, _) = nearest_on([to_curve_n(p.iso_u(params[j]))], q)
        row.push(
          distance_to_piece(
            surfaces[i],
            round,
            q,
            (params[j], lo + f * (hi - lo)),
          ),
        )
      }
      feet.push(row)
    }
    for j in 0..<(wires.length() - 1) {
      let (ta, tb) = (wires[j].hits[r].0, wires[j + 1].hits[r].0)
      let ts : Array[Double] = []
      let (lo, hi) = (fmin(ta, tb), fmax(ta, tb))
      let ends = [lo]
      for i in (lo.floor().to_int() + 1)..<rail.length() {
        if i.to_double() < hi {
          ends.push(i.to_double())
        }
      }
      ends.push(hi)
      let parts = {
        let q = 96 / (ends.length() - 1)
        if q < 4 {
          4
        } else {
          q
        }
      }
      for i in 1..<ends.length() {
        for k in 0..<parts {
          ts.push(
            ends[i - 1] +
            (ends[i] - ends[i - 1]) * (k.to_double() / parts.to_double()),
          )
        }
      }
      // the piece both rows' points lie nearest; along an edge between two pieces either
      let far = (s : Int32) => fmax(feet[j][s].0, feet[j + 1][s].0)
      let mut least = @double.infinity
      for s in 0..<pieces.length() {
        least = fmin(least, far(s))
      }
      let mut most = 0.0
      let mut fewest = @double.infinity
      for s in 0..<pieces.length() {
        if !(far(s) <= least + 1.0e-3 * tol) {
          continue
        }
        let ((_, _), (v0, v1)) = surfaces[s].domain()
        let (_, ua, va) = feet[j][s]
        let (_, ub, vb) = feet[j + 1][s]
        let dv = if round && vb - va > 0.5 * (v1 - v0) {
          vb - va - (v1 - v0)
        } else if round && vb - va < -0.5 * (v1 - v0) {
          vb - va + (v1 - v0)
        } else {
          vb - va
        }
        let rail_at = (t : Double) => {
          let k = if t.floor().to_int() > rail.length() - 2 {
            rail.length() - 2
          } else {
            t.floor().to_int()
          }
          lerp3(rail[k], rail[k + 1], t - k.to_double())
        }
        let line = (f : Double) => {
          let v = va + dv * f
          (
            ua + (ub - ua) * f,
            if round {
              v0 + rem_euclid(v - v0, v1 - v0)
            } else {
              v
            },
          )
        }
        // where the line is cut: at the rail's points and the skin's knots
        let cuts : Array[Double] = []
        for t in ends {
          cuts.push((t - ta) / (tb - ta))
        }
        let (ku, kv) = surfaces[s].knots()
        for k in ku {
          cuts.push((k - ua) / (ub - ua))
        }
        for k in kv {
          for turn in [-1.0, 0.0, 1.0] {
            if round || turn == 0.0 {
              cuts.push((k + turn * (v1 - v0) - va) / dv)
            }
          }
        }
        let mut worst = 0.0
        for f in cuts {
          if f > 0.0 && f < 1.0 {
            guard surfaces[s].derivs(line(f)) is Some((p, _, _)) else {
              raise Failed("loft rails: the skin")
            }
            worst = fmax(worst, distance(p, rail_at(ta + (tb - ta) * f)))
          }
        }
        for t in ts {
          if worst > (1.0 + NEAR_TOLERANCE) * tol {
            break
          }
          let guess = line((t - ta) / (tb - ta))
          worst = fmax(
            worst,
            distance_to_piece(surfaces[s], round, rail_at(t), guess).0,
          )
        }
        most = fmax(most, worst)
        fewest = fmin(fewest, worst)
      }
      if fewest > (1.0 + NEAR_TOLERANCE) * tol {
        strays[j] = true
      } else if most >= (1.0 - NEAR_TOLERANCE) * tol {
        unsure[j] = true
      }
    }
  }
  let out : Array[Int32] = []
  for j, x in strays {
    if x {
      out.push(j)
    } else if unsure[j] {
      raise Unsupported(
        "a loft that strays from a guide rail by just about its tolerance (whether the original adds a station there is not decided here)",
      )
    }
  }
  out
}

///|
/// Whether two sections' curves pair: the same degree and count, knots and weights within 1e-9.
fn curves_pair(a : @nurbs.CurveN, b : @nurbs.CurveN) -> Bool {
  let near = (x : Double, y : Double) => {
    (x - y).abs() <= 1.0e-9 * (1.0 + x.abs())
  }
  a.degree == b.degree &&
  a.ctrl.length() == b.ctrl.length() &&
  a.knots.length() == b.knots.length() &&
  a.knots.iter().zip(b.knots.iter()).all(x => near(x.0, x.1)) &&
  a.ctrl.iter().zip(b.ctrl.iter()).all(x => near(x.0[3], x.1[3]))
}

///|
/// The loft through the matched sections along three or more rails.
fn many_rail_skin(
  planes : Array[@values.Plane],
  matched : Array[MatchedSection],
  rails : Array[Array[@values.Vec3]],
  fit : RailFit,
  measured : Bool,
) -> Solid raise LoftError {
  let leaning = fit is LeaningWarp
  let made = section_runs(planes, matched, rails=true)
  let sections = unified_rows(made.map(r => r.map(x => x.curve)))
  let count = sections.length()
  let n = at(sections, 0).length()
  if count < 2 || n == 0 || !sections.iter().all(s => s.length() == n) {
    raise Invalid("the loft sections have different numbers of curves")
  }
  if n * count > 1000 {
    raise Unsupported("a loft along guide rails through more than 1000 curves")
  }
  for s in sections {
    for k, c in s {
      if !curves_pair(sections[0][k], c) {
        raise Unsupported(
          "a loft along three or more guide rails between lines and arcs, or arcs of unlike angles",
        )
      }
    }
  }
  let rails : Array[Array[@values.Vec3]] = {
    let out : Array[Array[@values.Vec3]] = []
    for r in rails {
      out.push(cleaned(r))
    }
    out
  }
  let size = sections_size(sections)
  let tol = fmax(size * 1.0e-4, 1.0e-6)
  // Where each rail meets each section: the place, the nudge onto it, and the crossing.
  let anchors : Array[Array[(Double, @values.Vec3, (Double, @values.Vec3))]] = []
  let given = sections.copy()
  let spans = if rails.length() > WARP_SPANS {
    rails.length()
  } else {
    WARP_SPANS
  }
  for k in 0..<n {
    let column = refine_column(given.map(s => s[k]), spans)
    for s, c in column {
      if k == 0 {
        sections[s] = []
      }
      sections[s].push(c)
    }
  }
  for r in rails {
    let row : Array[(Double, @values.Vec3, (Double, @values.Vec3))] = []
    for s, plane in planes {
      let hit = only_crossing(r, plane.origin, plane.normal())
      let (g, on, d) = nearest_on(sections[s], hit.1)
      if d > tol {
        raise Invalid(
          "a guide rail crosses a section's plane away from its curves: a rail has to pass through every section",
        )
      }
      row.push((g, on - hit.1, hit))
    }
    for other in anchors {
      for s, a in row {
        // the first and last places of a closed section are one
        let apart = (a.0 - other[s].0).abs()
        if fmin(apart, n.to_double() - apart) <= 1.0e-9 {
          raise Invalid("the guide rails meet a section at the same point")
        }
      }
    }
    anchors.push(row)
  }
  // The sections' parameters along the loft: the mean distance between their curves' starts.
  let along = [0.0]
  for i in 1..<count {
    let mut step = 0.0
    for k in 0..<n {
      step = step +
        distance(
          space_point(sections[i - 1][k].ctrl[0]),
          space_point(sections[i][k].ctrl[0]),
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
  // The plain loft between the sections, with the first section's weights.
  let across = across_points(
    sections.map(s => s.map(c => c.ctrl.map(space_point))),
    along,
  )
  let plain = (v : Double) => {
    let points = across(v)
    sections[0].mapi((k, c) => with_points(c, points[k]))
  }
  let normals : Array[@values.Vec3] = []
  for p in planes {
    let normal = p.normal()
    normals.push(
      match normals.last() {
        Some(before) if normal.dot(before) < 0.0 => normal.scale(-1.0)
        _ => normal
      },
    )
  }
  let station = (i : Int32, f : Double) => {
    let here = plain(along[i] + f * (along[i + 1] - along[i]))
    guard @geom.vector_unit(lerp3(normals[i], normals[i + 1], f))
      is Some(normal) else {
      raise Invalid("section planes turning through each other")
    }
    let gs : Array[Double] = []
    let pairs : Array[(@values.Vec3, @values.Vec3)] = []
    let hits : Array[(Double, @values.Vec3)] = []
    for r, rail in rails {
      let (a, b) = (anchors[r][i], anchors[r][i + 1])
      let g = between_places(a.0, b.0, f, n)
      let anchor = place_point(here, g)
      let hit = only_crossing(rail, anchor, normal)
      gs.push(g)
      pairs.push((anchor, hit.1 + a.1.scale(1.0 - f) + b.1.scale(f)))
      hits.push(hit)
    }
    (
      {
        span: i,
        f,
        section: None,
        curves: warp_station(here, gs, pairs, normal, size, leaning),
        hits,
      } : Wire)
  }
  let mut wires : Array[Wire] = []
  for s in 0..<count {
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
      curves: sections[s],
      hits: anchors.map(a => a[s].2),
    })
  }
  let mut pending = Array::makei(count - 1, i => (i, 0.5))
  while true {
    if wires.length() + pending.length() > MANY_MAX_WIRES {
      raise Unsupported(
        "a loft that \{wires.length()} sections and stations do not keep on its guide rails",
      )
    }
    for x in pending {
      wires.push(station(x.0, x.1))
    }
    wires = stable_sort(wires, (a, b) => {
      if a.span != b.span {
        a.span - b.span
      } else {
        total_cmp(a.f, b.f)
      }
    })
    let (through, skin, params) = many_skin(
      planes, matched, made, wires, measured, leaning,
    )
    let skin = skin.refined()
    let straying = straying_rows(skin, params, wires, rails, tol)
    if straying.is_empty() {
      let own : Array[Int32] = []
      for i, w in wires {
        if w.section is Some(_) {
          own.push(i)
        }
      }
      let solid = assembled(through, [skin], false)
      return {
        ..solid,
        origins: solid.origins.map(o => {
          match o {
            Side(loop_~, segments~) =>
              Side(loop_~, segments=own.map(i => segments[i]))
            o => o
          }
        }),
      }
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

///|
/// The skin through the rows, cubic across them, with the rows as it takes them and their places
/// on it. Where a row is not flat the rows are skinned as wires: started as given, and by
/// chords only.
fn many_skin(
  planes : Array[@values.Plane],
  matched : Array[MatchedSection],
  made : Array[Array[Run]],
  wires : Array[Wire],
  measured : Bool,
  leaning : Bool,
) -> (Array[Section], Skin, Array[Double]) raise LoftError {
  let tol = 2.0 * BODY_TOL
  let mut off = 0.0
  let through : Array[Section] = []
  for w in wires {
    let (origin, normal) = match w.section {
      Some(s) => {
        let segs = at(matched, s).segs
        (
          planes[s].to_world(loop_centroid(segs)),
          winding_normal(planes[s], segs),
        )
      }
      None => {
        let (origin, normal, h) = row_frame(w.curves)
        off = fmax(off, h)
        (origin, normal)
      }
    }
    let runs = w.curves.mapi((k, c) => {
      let numbers = match w.section {
        Some(s) => made[s][k].numbers
        None => []
      }
      ({ curve: of_curve_n(c), numbers, } : Run)
    })
    through.push({ origin, normal, loops: [runs], })
  }
  let flat = off <= 1000.0 * tol
  if off > 500.0 * tol && off < 2000.0 * tol {
    raise Unsupported(
      "a loft along guide rails whose stations are only nearly flat",
    )
  }
  let sections = if !flat {
    through
  } else {
    // a planar face's loop begins with the last of the curves it was given
    let turned = through.map(s => {
      ..s,
      loops: s.loops.map(l => {
        let n = l.length()
        Array::makei(n, i => l[(i + n - 1) % n])
      }),
    })
    if leaning {
      started(turned)
    } else {
      turned
    }
  }
  let layer : Array[SectionCurve] = []
  for s in sections {
    layer.push(joined_runs(at(s.loops, 0)))
  }
  let (skins, given) = unconditioned(
    [layer],
    3,
    if flat {
      sections.map(s => (s.origin, s.normal))
    } else {
      []
    },
    tol,
    measured,
    chord_ends=true,
  )
  let params = match given {
    Some(p) => p
    None => chord_params(compatible(layer), measured)
  }
  (sections, at(skins, 0), params)
}
