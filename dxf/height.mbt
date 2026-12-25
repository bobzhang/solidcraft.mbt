// Ported from crates/io/src/dxf3d.rs: whether a drawing leaves one plane.

///|
/// The point of an entity's own axes in the drawing, by DXF's rule for the axes of a normal.
fn in_space(p : Vec3, normal : Vec3) -> Vec3? {
  guard normal.normalized() is Some(n) else { return None }
  let up = if n.x.abs() < 1.0 / 64.0 && n.y.abs() < 1.0 / 64.0 {
    @values.vec3(0.0, 1.0, 0.0)
  } else {
    @values.vec3(0.0, 0.0, 1.0)
  }
  guard up.cross(n).normalized() is Some(x) else { return None }
  Some(x.scale(p.x) + n.cross(x).scale(p.y) + n.scale(p.z))
}

///|
/// Whether the drawing's lines, polylines, points, circles and arcs lie at more than one height:
/// a sketch has them all on its plane.
pub fn leaves_one_plane(text : String) -> Bool {
  try {
    let groups = groups(text)
    guard groups.search_by(g => g.0 == 2 && g.1 == "ENTITIES") is Some(start) else {
      return false
    }
    let k = drawing_unit(groups)
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    let see = (z : Double) => {
      if finite(z) {
        lo = fmin(lo, z * k)
        hi = fmax(hi, z * k)
      }
    }
    // The axes of the polyline whose vertices follow, `None` for a mesh's.
    let mut axes : Vec3? = None
    for e in section(groups, start) {
      let or = (code : Int32) => e.get(code).unwrap_or(0.0)
      let normal = if [210, 220, 230].iter().any(c => e.get(c) is Some(_)) {
        @values.vec3(or(210), or(220), or(230))
      } else {
        up
      }
      let see_at = (x : Double, y : Double, z : Double, normal : Vec3) => {
        if in_space(@values.vec3(x, y, z), normal) is Some(p) {
          see(p.z)
        }
      }
      match e.kind {
        "LINE" => {
          see(or(30))
          see(or(31))
        }
        "POINT" => see(or(30))
        "CIRCLE" | "ARC" => {
          let round = e.kind == "CIRCLE" || whole_turns(or(50), or(51))
          let start = if round { 0.0 } else { or(50) * (PI / 180.0) }
          let sweep = if round {
            TAU
          } else {
            rem_euclid(or(51) * (PI / 180.0) - start, TAU)
          }
          for i in 0..<=32 {
            let on = from_angle(start + sweep * i.to_double() / 32.0)
            let r = or(40)
            see_at(or(10) + on.x * r, or(20) + on.y * r, or(30), normal)
          }
        }
        "LWPOLYLINE" => {
          let ys = e.numbers
            .iter()
            .filter(f => f.0 == 20)
            .map(f => f.1)
            .collect()
          let mut index = 0
          for f in e.numbers {
            if f.0 == 10 {
              if index < ys.length() {
                see_at(f.1, ys[index], or(38), normal)
              }
              index += 1
            }
          }
        }
        "POLYLINE" =>
          axes = if e.flag(16L | 64L) {
            None
          } else if e.flag(8L) {
            Some(up)
          } else {
            Some(normal)
          }
        "VERTEX" =>
          if axes is Some(normal) && !e.flag(16L | 128L) {
            see_at(or(10), or(20), or(30), normal)
          }
        _ => ()
      }
    }
    hi - lo > 1.0e-6
  } catch {
    _ => false
  }
}

///|
let up : Vec3 = @values.vec3(0.0, 0.0, 1.0)
