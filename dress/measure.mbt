// New in this port, not ported: a body's volume and area from its record, by Gauss integration
// over the trimmed faces (Green's theorem along the pcurves). It is this package's check on
// what it makes; `mesh` and `tess` have the original's measures.

///|
/// The 16-point Gauss-Legendre rule on [-1, 1]: the positive nodes and their weights.
let gauss_16 : ReadOnlyArray[(Double, Double)] = [
  (0.09501250983763744, 0.1894506104550685),
  (0.28160355077925891, 0.18260341504492359),
  (0.45801677765722739, 0.16915651939500254),
  (0.61787624440264375, 0.14959598881657673),
  (0.75540440835500303, 0.12462897125553387),
  (0.86563120238783174, 0.09515851168249279),
  (0.94457502307323258, 0.06225352393864789),
  (0.98940093499164993, 0.02715245941175409),
]

///|
/// Calls `f(t, weight)` at the rule's points on [a, b].
fn gauss(
  a : Double,
  b : Double,
  f : (Double, Double) -> Unit raise DressError,
  rule~ : ReadOnlyArray[(Double, Double)] = gauss_16,
) -> Unit raise DressError {
  let mid = 0.5 * (a + b)
  let half = 0.5 * (b - a)
  for node in rule {
    f(mid - half * node.0, half * node.1)
    f(mid + half * node.0, half * node.1)
  }
}

///|
/// `[a, b]` cut at the breaks inside it.
fn cut_at(a : Double, b : Double, breaks : Array[Double]) -> Array[Double] {
  let (lo, hi) = if a < b { (a, b) } else { (b, a) }
  let out = [lo]
  for k in breaks {
    if k > lo && k < hi {
      out.push(k)
    }
  }
  out.push(hi)
  if a > b {
    out.rev_in_place()
  }
  out
}

///|
/// `cuts` with the parameters added at which the pcurve crosses one of the surface's knots, so
/// that every piece runs over one polynomial span of it.
fn crossings(
  curve : @brep.Curve2,
  cuts : Array[Double],
  u_breaks : Array[Double],
  v_breaks : Array[Double],
) -> Array[Double] raise DressError {
  let out : Array[Double] = []
  for i in 0..<cuts.length() {
    let a = at(cuts, i)
    out.push(a)
    guard cuts.get(i + 1) is Some(b) else { continue }
    let inside : Array[Double] = []
    let (p, _) = pcurve_at(curve, a)
    let (q, _) = pcurve_at(curve, b)
    for axis in 0..<2 {
      let read = (w : @values.Vec2) => if axis == 0 { w.x } else { w.y }
      for k in (if axis == 0 { u_breaks } else { v_breaks }) {
        let below = read(p) < k
        if read(p) == k || read(q) == k || below == (read(q) < k) {
          continue
        }
        let mut lo = a
        let mut hi = b
        for _ in 0..<60 {
          let m = 0.5 * (lo + hi)
          let (w, _) = pcurve_at(curve, m)
          if (read(w) < k) == below {
            lo = m
          } else {
            hi = m
          }
        }
        inside.push(0.5 * (lo + hi))
      }
    }
    inside.sort()
    out.append(inside)
  }
  out
}

///|
/// The straight pieces of (u, v) missing from a loop: a record has no edge for a side of the
/// domain that is one point in space (a cone's apex, a sphere's pole). A loop round a closed
/// surface without a seam ends a period from where it starts; that gap is no part of it.
fn DFace::gaps(
  self : DFace,
  uses : Array[DUse],
  draft : Draft,
) -> Array[(@values.Vec2, @values.Vec2)] raise DressError {
  let surface = self.nurbs.unwrap_or(self.surface)
  let ((u0, u1), (v0, v1)) = self.domain
  let least = 1.0e-9 * fmax((u1 - u0).abs(), (v1 - v0).abs())
  let out = []
  let n = uses.length()
  for i, q in uses {
    let next = at(uses, (i + 1) % n)
    let (a0, a1) = at(draft.edges, q.edge).interval
    let (b0, b1) = at(draft.edges, next.edge).interval
    let (p, _) = pcurve_at(q.pcurve, if q.forward { a1 } else { a0 })
    let (r, _) = pcurve_at(next.pcurve, if next.forward { b0 } else { b1 })
    let step = r - p
    if fmax(step.x.abs(), step.y.abs()) <= least || surface is Plane(..) {
      continue
    }
    let (from, _, _) = surface_at(surface, p.x, p.y)
    let mut point = true
    for k in [0.25, 0.5, 0.75, 1.0] {
      let (s, _, _) = surface_at(surface, p.x + step.x * k, p.y + step.y * k)
      if (s - from).len() > 1.0e-4 {
        point = false
      }
    }
    if point {
      out.push((p, r))
    }
  }
  out
}

///|
/// Every loop ends in (u, v) where it starts, without a step.
fn DFace::closes(self : DFace, draft : Draft) -> Bool raise DressError {
  let ((u0, u1), (v0, v1)) = self.domain
  let least = 1.0e-7 * fmax((u1 - u0).abs(), (v1 - v0).abs())
  for l in self.loops {
    for i, q in l {
      let next = at(l, (i + 1) % l.length())
      let (a0, a1) = at(draft.edges, q.edge).interval
      let (b0, b1) = at(draft.edges, next.edge).interval
      let (p, _) = pcurve_at(q.pcurve, if q.forward { a1 } else { a0 })
      let (r, _) = pcurve_at(next.pcurve, if next.forward { b0 } else { b1 })
      guard fmax((r.x - p.x).abs(), (r.y - p.y).abs()) <= least else {
        return false
      }
    }
  }
  true
}

///|
/// The distinct knots of a rational spline of `count` control points, with each span in four
/// where its degree is that of a curvature-continuous section (`smooth.mbt`): its weight comes
/// to nothing at complex parameters too near the span for one rule over all of it.
fn fine_breaks(knots : Array[Double], count : Int32) -> Array[Double] {
  let breaks = distinct(knots)
  guard knots.length() - count - 1 >= 7 else { return breaks }
  let out : Array[Double] = []
  for i, k in breaks {
    if i > 0 {
      let last = breaks[i - 1]
      for j in 1..<4 {
        out.push(last + (k - last) * j.to_double() / 4.0)
      }
    }
    out.push(k)
  }
  out
}

///|
/// A face's share of three times the volume about `about`, and its area.
fn face_measure(
  face : DFace,
  draft : Draft,
  about : @values.Vec3,
  coarse : Bool,
) -> (Double, Double) raise DressError {
  let surface = face.nurbs.unwrap_or(face.surface)
  let (u_breaks, v_breaks) = match surface {
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (
        fine_breaks(u_knots, homogeneous.length()),
        fine_breaks(v_knots, at(homogeneous, 0).length()),
      )
    _ => surface_breaks(surface)
  }
  if face.loops is [only] &&
    (surface is Spline(..) || surface is RationalSpline(..)) &&
    whole_rectangle(only, draft) is Some((us, vs, ahead)) {
    let (u_knots, v_knots, net) = match surface {
      Spline(u_knots~, v_knots~, points~) =>
        (u_knots, v_knots, points.map(r => r.map(p => weighted(p, 1.0))))
      RationalSpline(u_knots~, v_knots~, homogeneous~) =>
        (u_knots, v_knots, homogeneous)
      _ => raise Broken("a spline that isn't one")
    }
    let (volume, area) = tensor_measure(
      u_knots,
      v_knots,
      net,
      (u_breaks, v_breaks),
      (us, vs),
      about,
      coarse,
    )
    return (
      if ahead == face.forward {
        volume
      } else {
        -volume
      },
      if ahead {
        area
      } else {
        -area
      },
    )
  }
  // (on a plane from one of its own corners: its domain may lie far off, and a corner that is
  // open by a ten-millionth would count by that way)
  let u0 = match (surface, face.loops) {
    (Plane(..), [[q, ..], ..]) =>
      pcurve_at(q.pcurve, at(draft.edges, q.edge).interval.0).0.x
    _ => face.domain.0.0
  }
  let v0 = face.domain.1.0
  // across v where u runs over many spans, as along a thread's turns
  let upward = u_breaks.length() > 16 &&
    u_breaks.length() > 4 * v_breaks.length() &&
    face.closes(draft)
  // a cylinder's or cone's straight lines need no more than four points
  let ruled = match surface {
    RationalSpline(v_knots~, homogeneous~, ..) =>
      v_knots.length() - at(homogeneous, 0).length() == 2
    _ => false
  }
  let mut volume = 0.0
  let mut area = 0.0
  let flat = match surface {
    Plane(origin~, u_axis~, v_axis~) => {
      let n = u_axis.cross(v_axis)
      Some(((origin - about).dot(n), n.len()))
    }
    _ => None
  }
  let line = along_u(surface)
  let column = lines_of_v(surface)
  for l in face.loops {
    let sides : Array[(@brep.Curve2, (Double, Double), Double)] = []
    for q in l {
      sides.push(
        (
          q.pcurve,
          at(draft.edges, q.edge).interval,
          if q.forward {
            1.0
          } else {
            -1.0
          },
        ),
      )
    }
    for gap in face.gaps(l, draft) {
      sides.push((straight2((0.0, 1.0), gap.0, gap.1), (0.0, 1.0), 1.0))
    }
    for side in sides {
      let (pcurve, (t0, t1), sign) = side
      let cuts = crossings(
        pcurve,
        cut_at(
          t0,
          t1,
          match pcurve {
            RationalSpline(knots~, homogeneous~) =>
              fine_breaks(knots, homogeneous.length())
            _ => pcurve_breaks(pcurve)
          },
        ),
        u_breaks,
        v_breaks,
      )
      for k in 1..<cuts.length() {
        gauss(at(cuts, k - 1), at(cuts, k), (t, w) => {
          let (p, d) = pcurve_at(pcurve, t)
          let dv = (if upward { -d.x } else { d.y }) * w * sign
          if dv != 0.0 {
            match flat {
              Some((height, size)) => {
                volume += height * (p.x - u0) * dv
                area += size * (p.x - u0) * dv
              }
              None if upward => {
                let vs = cut_at(v0, p.y, v_breaks)
                (column.0)(p.x)
                for j in 1..<vs.length() {
                  gauss(
                    rule=if ruled { gauss_4 } else { gauss_16 },
                    at(vs, j - 1),
                    at(vs, j),
                    (v, wv) => {
                      let (s, su, sv) = (column.1)(v)
                      let n = su.cross(sv)
                      volume += (s - about).dot(n) * wv * dv
                      area += n.len() * wv * dv
                    },
                  )
                }
              }
              None => {
                let us = cut_at(u0, p.x, u_breaks)
                (line.0)(p.y)
                for j in 1..<us.length() {
                  gauss(at(us, j - 1), at(us, j), (u, wu) => {
                    let (s, su, sv) = (line.1)(u)
                    let n = su.cross(sv)
                    volume += (s - about).dot(n) * wu * dv
                    area += n.len() * wu * dv
                  })
                }
              }
            }
          }
        })
      }
    }
  }
  if !face.forward {
    volume = -volume
  }
  (volume, area)
}

///|
/// The draft's volume and area. `coarse` takes fewer points on the walls of sweeps and coils:
/// for a volume to about 1e-7, the area to no better. `facing`: refuse a face whose loops run
/// against its sense, of a negative area, which the volume doesn't show.
/// `from`: the point the volume is taken about, the first vertex without it; it matters where the
/// faces meet to their edges' tolerance only.
fn Draft::measure(
  self : Draft,
  coarse~ : Bool = false,
  facing~ : Bool = false,
  from? : @values.Vec3,
) -> (Double, Double) raise DressError {
  let about = match (from, self.vertices.get(0)) {
    (Some(p), _) => p
    (None, Some(v)) => v.point
    (None, None) => v3(0.0, 0.0, 0.0)
  }
  let mut volume = 0.0
  let mut area = 0.0
  for f in self.faces {
    let (v, a) = face_measure(f, self, about, coarse)
    guard !facing || a > 0.0 else { raise Broken("a face inside out") }
    volume += v
    area += a
  }
  (volume / 3.0, area)
}

///|
/// A body's volume and area, from its record alone. Refused for a body of several lumps or on
/// surfaces this package doesn't evaluate.
pub fn measure(body : @brep.Brep) -> (Double, Double) raise DressError {
  let draft = Draft::reading(body)
  draft.measure()
}
