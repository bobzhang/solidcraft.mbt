// The bead's faces as the sewing takes them: a leg's piece on its part's own plane or cylinder,
// a strip of the bead's face ruled between two of its curves, and a flat end. Ported from
// `crates/weld-curved/src/shell.rs`.

///|
/// How far (radians) before a cylinder face's first point its surface is taken to start.
const MARGIN = 0.05

///|
priv enum SurfSpec {
  /// Through the point, square to the face's way out.
  Plane(Vec3)
  /// Round `axis` through `origin`, from the direction `start` by `sweep`.
  Round(
    origin~ : Vec3,
    axis~ : Vec3,
    radius~ : Double,
    start~ : Vec3,
    sweep~ : Double,
  )
  /// Ruled between two chains of as many pieces that run the same way.
  Ruled(Array[Vec3], Array[Vec3])
}

///|
/// A face of the bead: its loop, counter-clockwise about `outward`, the way out of the bead at
/// `probe`, a point of it.
priv struct FaceSpec {
  edges : Array[EdgeSpec]
  surface : SurfSpec
  probe : Vec3
  outward : Vec3
}

///|
/// The loop `edges` (each starting where the one before ends) turned to run counter-clockwise
/// about `outward`. `None` for a loop with no area.
fn orient(edges : Array[EdgeSpec], outward : Vec3) -> Array[EdgeSpec]? {
  let points = []
  for e in edges {
    points.append(e.points())
  }
  let mut mean = vec3_zero
  for p in points {
    mean = mean + p
  }
  mean = mean.scale(1.0 / points.length().max(1).to_double())
  let mut area = vec3_zero
  for i, p in points {
    let next = points[(i + 1) % points.length()]
    area = area + (p - mean).cross(next - mean)
  }
  if !(area.len() > 1.0e-12) {
    return None
  }
  if area.dot(outward) >= 0.0 {
    return Some(edges)
  }
  Some(edges.rev().map(e => e.reversed()))
}

///|
/// A face of the bead lying on a part's own surface `surf`, bounded by `edges`; `inside` is a
/// point near the face's middle. The bead's material is on the far side of the part's surface,
/// so the face looks into the part.
fn stock_face(surf : Surf, edges : Array[EdgeSpec], inside : Vec3) -> FaceSpec? {
  let p = surf.onto(inside)
  guard surf.normal(p) is Some(n) else { return None }
  let outward = -n
  guard orient(edges, outward) is Some(edges) else { return None }
  match surf {
    Plane(..) => Some({ edges, surface: Plane(p), probe: p, outward, })
    Cylinder(origin~, axis~, radius~, ..) => {
      let v = p - origin
      guard (v - axis.scale(v.dot(axis))).normalized() is Some(e1) else {
        return None
      }
      let e2 = axis.cross(e1)
      // how far round the axis the face reaches, either way from its middle
      let mut lo = 0.0
      let mut hi = 0.0
      for e in edges {
        for q in e.points() {
          let w = q - origin
          let angle = @det.atan2(w.dot(e2), w.dot(e1))
          lo = lo.min(angle)
          hi = hi.max(angle)
        }
      }
      let (sin, cos) = @det.sin_cos(lo - MARGIN)
      let start = e1.scale(cos) + e2.scale(sin)
      Some({
        edges,
        surface: Round(
          origin~,
          axis~,
          radius~,
          start~,
          sweep=hi - lo + 2.0 * MARGIN,
        ),
        probe: p,
        outward,
      })
    }
  }
}

///|
/// A strip of the bead's face, ruled between the curves `a` and `b` (two chains of as many
/// pieces, running the same way); `probe` is a point of it and `outward` the way out of the bead
/// there.
fn strip(a : EdgeSpec, b : EdgeSpec, probe : Vec3, outward : Vec3) -> FaceSpec? {
  guard a is Chain(over) && b is Chain(under) else { return None }
  let (a0, a1) = a.ends()
  let (b0, b1) = b.ends()
  let edges = [a, EdgeSpec::Line(a1, b1), b.reversed(), EdgeSpec::Line(b0, a0)]
  orient(edges, outward).map(edges => {
    edges,
    surface: Ruled(over, under),
    probe,
    outward,
  })
}

///|
/// A flat end of the bead, bounded by `edges`, looking along `outward`.
fn cap(edges : Array[EdgeSpec], on : Vec3, outward : Vec3) -> FaceSpec? {
  orient(edges, outward).map(edges => {
    edges,
    surface: Plane(on),
    probe: on,
    outward,
  })
}
