///|
/// The most one facet of the display mesh turns (radians): 20 degrees, so a
/// quarter turn is drawn with at least five facets, a full circle with at
/// least 18.
pub const DISPLAY_ANGLE : Double = 0.3490658503988659

///|
/// How closely a mesh follows the exact surfaces.
#derive(Eq, Debug)
pub(all) struct MeshTolerance {
  /// The farthest a facet or an edge segment may stand off the surface or
  /// curve it stands for (mm). Not finite or not positive: 0.05 mm. Never finer
  /// than a millionth of the body.
  chord : Double
  /// The most a facet may turn (radians, at least one degree) where its sag is
  /// above a thousandth of `chord`; `None`: `chord` alone.
  angle : Double?
}

///|
/// `chord` alone.
pub fn MeshTolerance::chord(chord : Double) -> MeshTolerance {
  { chord, angle: None, }
}

///|
/// What a viewport draws: `chord`, and no facet turning more than
/// `DISPLAY_ANGLE`, so small radii on a large body look round too.
pub fn MeshTolerance::display(chord : Double) -> MeshTolerance {
  { chord, angle: Some(DISPLAY_ANGLE), }
}

///|
/// The display mesh of a body of size `size` (its box diagonal): 1/1000 of it,
/// at least 1 µm, at `DISPLAY_ANGLE`.
pub fn MeshTolerance::display_of(size : Double) -> MeshTolerance {
  MeshTolerance::display(larger(size * 1.0e-3, 1.0e-3))
}

///|
/// For export to a mesh format (STL, 3MF, OBJ) of a body of size `size`:
/// 1/5000 of it, at least 1 µm, the chord alone.
pub fn MeshTolerance::export_of(size : Double) -> MeshTolerance {
  MeshTolerance::chord(larger(size * 2.0e-4, 1.0e-3))
}

///|
/// A key that tells tolerances apart bit for bit, for keeping meshes made at
/// each.
pub fn MeshTolerance::key(self : MeshTolerance) -> (UInt64, UInt64) {
  (
    self.chord.reinterpret_as_uint64(),
    match self.angle {
      Some(a) => a.reinterpret_as_uint64()
      None => 0xFFFF_FFFF_FFFF_FFFFUL
    },
  )
}
