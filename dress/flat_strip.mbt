// New in this port, not ported: a chamfer made as one of a curved edge, as for an end at a cone, is
// a flat face where its edge is straight and its walls are flat. SolidCraft writes it as one, and
// what comes after it finds one.

///|
/// The face on its plane, where all the points of its net lie on one.
fn DFace::laid_flat(self : DFace, draft : Draft) -> DFace raise DressError {
  guard self.surface is RationalSpline(homogeneous~, ..) else { return self }
  let ((u0, u1), (v0, v1)) = self.domain
  let (o, along, across) = surface_at(
    self.surface,
    0.5 * (u0 + u1),
    0.5 * (v0 + v1),
  )
  let u_axis = unit_of(along)
  let normal = unit_of(along.cross(across))
  for row in homogeneous {
    for h in row {
      let p = v3(h.x / h.w, h.y / h.w, h.z / h.w)
      // (a place that isn't a number isn't on it)
      guard (p - o).dot(normal).abs() <= 1.0e-9 else { return self }
    }
  }
  let surface : @brep.Surface = Plane(
    origin=o,
    u_axis~,
    v_axis=normal.cross(u_axis),
  )
  let loops = self.loops.map(l => {
    l.map(q => { ..q, pcurve: plane_pcurve(surface, at(draft.edges, q.edge)), })
  })
  { ..self, surface, nurbs: None, domain: around(loops), loops, }
}
