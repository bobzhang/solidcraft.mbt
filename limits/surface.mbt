// How near a body's mesh comes to other triangles, for what is no body of the design.

///|
/// Triangles where they stand, with what finds the near ones among them.
struct Surface {
  mesh : PlacedMesh
}

///|
/// Triangles that name no point of `points` are left out.
pub fn Surface::of(
  points : Array[@values.Vec3],
  triangles : Array[(Int32, Int32, Int32)],
) -> Surface {
  let list = []
  let there = (i : Int32) => i >= 0 && i < points.length()
  for t in triangles {
    if there(t.0) && there(t.1) && there(t.2) {
      list.push(Triangle::{ a: points[t.0], b: points[t.1], c: points[t.2], })
    }
  }
  let bounds = @geom.Aabb3::from_iter(
    list.iter().flat_map(t => [t.a, t.b, t.c].iter()),
  )
  { mesh: { triangles: list, bounds, tree: None, }, }
}

///|
/// How near `few` triangles come to these and where on these: 0 where they cross, and where one
/// lies inside the other if both are `closed`. `None` for further than `limit`. And how many boxes
/// and triangles were looked at.
pub fn Surface::nearest(
  self : Surface,
  few : Surface,
  limit : Double,
  closed~ : Bool,
) -> ((Double, @values.Vec3)?, Int32) {
  let work = { spent: 0.0, }
  let gap = mesh_gap(few.mesh, self.mesh, limit, work, closed~)
  (gap.map(g => (g.0, g.2)), work.spent.to_int())
}
