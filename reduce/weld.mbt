// New: an STL file's triangles on shared corners.

///|
/// Triangles given by three corners each, as an STL file has them, with one number for all corners
/// in one place. `corner` gives the corners one after another.
pub fn weld(
  count : Int32,
  corner : (Int32) -> @values.Vec3,
) -> (Array[@values.Vec3], Array[(Int32, Int32, Int32)]) {
  let points = []
  // Open addressing, twice as many places as corners at least.
  let mut places = 16
  while places < 6 * count {
    places = places * 2
  }
  let table = FixedArray::make(places, -1)
  let number = (i : Int32) => {
    let p = corner(i)
    // -0 is 0.
    let p = @values.vec3(p.x + 0.0, p.y + 0.0, p.z + 0.0)
    let mut h = 0x9E3779B97F4A7C15UL
    for x in [p.x, p.y, p.z] {
      h = (h ^ x.reinterpret_as_uint64()) * 0xFF51AFD7ED558CCDUL
      h = h ^ (h >> 32)
    }
    let mut k = (h & 0x7FFFFFFFUL).to_int() & (places - 1)
    while table[k] >= 0 && points[table[k]] != p {
      k = (k + 1) & (places - 1)
    }
    if table[k] < 0 {
      table[k] = points.length()
      points.push(p)
    }
    table[k]
  }
  let triangles = Array::makei(count, i => {
    let a = number(3 * i)
    let b = number(3 * i + 1)
    (a, b, number(3 * i + 2))
  })
  (points, triangles)
}
