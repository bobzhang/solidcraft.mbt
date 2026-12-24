// New in this port, not ported: what a made body must pass before it is returned.

///|
/// How far a face's edge may lie from the edge itself, as a multiple of the edge's tolerance.
const EDGE_SLACK : Double = 1.0

///|
/// The draft holds together: every edge used twice in opposite senses, every loop closed in
/// space and in its face's parameters, every pcurve over its edge, every edge on its vertices.
fn Draft::check_joined(self : Draft) -> Unit raise DressError {
  let senses : Array[Array[Bool]] = self.edges.map(_ => [])
  for f in self.faces {
    let surface = f.nurbs.unwrap_or(f.surface)
    for l in f.loops {
      for i, q in l {
        let e = at(self.edges, q.edge)
        at(senses, q.edge).push(q.forward == f.forward)
        let next = at(l, if i + 1 == l.length() { 0 } else { i + 1 })
        let last = q.end(self)
        guard last == next.start(self) else { raise Broken("an open loop") }
        // the loop is closed in (u, v), measured on the surface
        let (a, _) = pcurve_at(
          q.pcurve,
          if q.forward {
            e.interval.1
          } else {
            e.interval.0
          },
        )
        let ne = at(self.edges, next.edge)
        let (b, _) = pcurve_at(
          next.pcurve,
          if next.forward {
            ne.interval.0
          } else {
            ne.interval.1
          },
        )
        let (_, su, sv) = surface_at(surface, a.x, a.y)
        let gap = (su.scale(a.x - b.x) + sv.scale(a.y - b.y)).len()
        guard gap <= 2.0 * at(self.vertices, last).tolerance else {
          raise Broken("a loop open in its face's parameters by \{gap}")
        }
        for t in samples(e.interval, pcurve_breaks(q.pcurve)) {
          let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), t)
          let (uv, _) = pcurve_at(q.pcurve, t)
          let (s, _, _) = surface_at(surface, uv.x, uv.y)
          let off = (s - p).len()
          guard off <= EDGE_SLACK * e.tolerance else {
            raise Broken("an edge \{off} mm off its face")
          }
        }
      }
    }
  }
  for i, e in self.edges {
    let s = at(senses, i)
    if s.is_empty() {
      continue
    }
    guard s.length() == 2 && at(s, 0) != at(s, 1) else {
      raise Broken("an edge whose faces don't meet")
    }
    let curve = e.nurbs.unwrap_or(e.curve)
    let (p, _) = curve_at(curve, e.interval.0)
    let (q, _) = curve_at(curve, e.interval.1)
    let a = at(self.vertices, e.ends.0)
    let b = at(self.vertices, e.ends.1)
    guard (p - a.point).len() <= a.tolerance &&
      (q - b.point).len() <= b.tolerance else {
      raise Broken("an edge off its vertices")
    }
  }
}

///|
/// Parameters to check an edge at: six steps along it, or half steps of its pcurve's spans
/// where those are more.
fn samples(
  interval : (Double, Double),
  breaks : Array[Double],
) -> Array[Double] {
  let (a, b) = interval
  let out : Array[Double] = []
  if breaks.length() > 4 {
    for i, k in breaks {
      if k >= a && k <= b {
        out.push(k)
      }
      if breaks.get(i + 1) is Some(next) {
        let m = 0.5 * (k + next)
        if m > a && m < b {
          out.push(m)
        }
      }
    }
  } else {
    for k in 0..<=6 {
      out.push(a + (b - a) * (k.to_double() / 6.0))
    }
  }
  out
}

///|
/// The finished body, once it passes: joined, a valid record, and of the volume `expected`
/// to within `within` of the operand's (or result's) size.
fn Draft::checked(
  self : Draft,
  volume : (Double) -> Bool,
  warning~ : String = "",
  coarse~ : Bool = false,
) -> Dressed raise DressError {
  self.check_joined()
  let (v, _) = self.measure(coarse~, facing=true)
  guard volume(v) else { raise Broken("a volume of \{v}") }
  let made = self.finish(warning~)
  made.body.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  made
}
