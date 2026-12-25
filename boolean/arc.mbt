// Not a port (see error.mbt): arcs, the pieces of curve the faces are cut along.

///|
priv enum ArcSource {
  /// A piece of an operand's edge.
  Piece(Int32)
  /// A piece of where two faces' surfaces meet.
  Cut(Section, Int32, Int32)
  /// Edges of one circle or ellipse that run on into each other, and the parameters their
  /// records have at the start and the end.
  Joined(Section, Double, Double)
}

///|
priv struct Arc {
  id : Int32
  src : ArcSource
  crv : Crv
  t0 : Double
  t1 : Double
  v0 : Int32
  v1 : Int32
  box : Box
  /// Whether it lies on each operand's boundary.
  mut on_a : Bool
  mut on_b : Bool
  /// Whether the two surfaces only touch along it: an edge all the same.
  soft : Bool
}

///|
fn Arc::middle(self : Arc) -> @values.Vec3 {
  self.crv.at(0.5 * (self.t0 + self.t1))
}

///|
/// Whether the arc runs within `eps` of `other` and between its ends.
fn Arc::same_run(self : Arc, other : Arc, eps : Double) -> Bool {
  if !self.box.meets(other.box, eps) {
    return false
  }
  for f in [0.5, 0.2113, 0.7887] {
    let p = self.crv.at(self.t0 + f * (self.t1 - self.t0))
    if other.crv.nearest(p, other.t0, other.t1).1 > eps {
      return false
    }
  }
  true
}
