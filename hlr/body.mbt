// `solidcore-hlr/src/hlr/body.rs`: a body as hidden lines read it. The record's edges and faces
// are taken as they are; a face carries besides how far its surface may lie from what it is.

///|
/// A face: its surface as its producer names it, its NURBS form where its parameters are on one,
/// its rectangle in those parameters and its loops, the outer first.
pub(all) struct HlrFace {
  surface : @brep.Surface
  nurbs : @brep.Surface?
  domain : ((Double, Double), (Double, Double))
  loops : Array[@brep.Loop]
  /// How far `surface` may lie from what the face is (mm); 0 where it is the face itself.
  bound : Double
}

///|
/// A body: the points of its vertices, its edges and its faces.
pub(all) struct HlrBody {
  vertices : Array[Vec3]
  edges : Array[@brep.Edge]
  faces : Array[HlrFace]
}

///|
/// The body of a record, every surface taken as what its face is; a blend's or a sweep's geometry is
/// its spline form.
pub fn HlrBody::of_brep(b : @brep.Brep) -> HlrBody {
  {
    vertices: b.vertices.map(v => v.point),
    edges: b.edges,
    faces: b.faces.map(f => {
      surface: match (f.surface, f.nurbs) {
        (Blend(..) | Sweep(..), Some(form)) => form
        (surface, _) => surface
      },
      nurbs: f.nurbs,
      domain: f.domain,
      loops: f.loops,
      bound: 0.0,
    }),
  }
}

///|
fn moved_frame(f : @brep.Frame, t : Vec3) -> @brep.Frame {
  { ..f, origin: f.origin + t, }
}

///|
fn moved_point(h : HPoint, t : Vec3) -> HPoint {
  { x: h.x + t.x * h.w, y: h.y + t.y * h.w, z: h.z + t.z * h.w, w: h.w, }
}

///|
fn moved_curve(c : @brep.Curve, t : Vec3) -> @brep.Curve {
  match c {
    Line(start~, end~) => Line(start=start + t, end=end + t)
    Circle(frame~, radius~) => Circle(frame=moved_frame(frame, t), radius~)
    Ellipse(frame~, radii~) => Ellipse(frame=moved_frame(frame, t), radii~)
    Polyline(points~) => Polyline(points=points.map(p => p + t))
    Spline(knots~, points~) => Spline(knots~, points=points.map(p => p + t))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(h => moved_point(h, t)),
      )
    SurfaceIntersection(surfaces~, leader~, tolerance~) =>
      SurfaceIntersection(
        surfaces=(moved_surface(surfaces.0, t), moved_surface(surfaces.1, t)),
        leader=moved_curve(leader, t),
        tolerance~,
      )
  }
}

///|
/// The surface moved by `t`. A blend's or a sweep's definition is left as it is: such a face is
/// drawn from its NURBS form.
fn moved_surface(s : @brep.Surface, t : Vec3) -> @brep.Surface {
  match s {
    Plane(origin~, u_axis~, v_axis~) =>
      Plane(origin=origin + t, u_axis~, v_axis~)
    PlaneThrough(origin~, u_point~, v_point~) =>
      PlaneThrough(origin=origin + t, u_point=u_point + t, v_point=v_point + t)
    Cylinder(frame~, radius~) => Cylinder(frame=moved_frame(frame, t), radius~)
    Cone(frame~, radius_at_origin~, half_angle~) =>
      Cone(frame=moved_frame(frame, t), radius_at_origin~, half_angle~)
    Sphere(frame~, radius~) => Sphere(frame=moved_frame(frame, t), radius~)
    Torus(frame~, major_radius~, minor_radius~, tube_start~) =>
      Torus(
        frame=moved_frame(frame, t),
        major_radius~,
        minor_radius~,
        tube_start~,
      )
    BallPatch(center~, radius~) => BallPatch(center=center + t, radius~)
    Spline(u_knots~, v_knots~, points~) =>
      Spline(u_knots~, v_knots~, points=points.map(r => r.map(p => p + t)))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      RationalSpline(
        u_knots~,
        v_knots~,
        homogeneous=homogeneous.map(r => r.map(h => moved_point(h, t))),
      )
    PlacedRevolution(profile~, origin~, axis~, matrix~, forward~) =>
      PlacedRevolution(
        profile~,
        origin~,
        axis~,
        matrix=placed_by(matrix, t),
        forward~,
      )
    Blend(_) | Sweep(_) => s
  }
}

///|
/// The body moved by `t`.
fn HlrBody::moved(self : HlrBody, t : Vec3) -> HlrBody {
  {
    vertices: self.vertices.map(p => p + t),
    edges: self.edges.map(e => {
      ..e,
      curve: moved_curve(e.curve, t),
      nurbs: e.nurbs.map(c => moved_curve(c, t)),
    }),
    faces: self.faces.map(f => {
      ..f,
      surface: moved_surface(f.surface, t),
      nurbs: f.nurbs.map(s => moved_surface(s, t)),
    }),
  }
}

///|
/// An affine matrix by its columns, then a translation by `t`.
fn placed_by(matrix : Array[HPoint], t : Vec3) -> Array[HPoint] {
  matrix.mapi((i, c) => if i == 3 { moved_point(c, t) } else { c })
}
