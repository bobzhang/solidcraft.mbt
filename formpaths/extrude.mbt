// The cage of a profile extruded, and the words of a refusal.
// Ported from `crates/feature-forms/src/profile_extrusion.rs`.

///|
/// The sharpness that keeps an edge sharp at every level.
const SHARP : Double = 10.0

///|
/// The cage of the profile that the network's one chain is. `pieces` has the smooth pieces of a curve
/// by its name; a curve without any is a polyline. The points of the curves lie on the profile, and
/// the chords between them at most `tolerance` from it. The profile goes along the normal of its
/// plane, the one of the two that points along `toward` when that is given (a sketch plane's normal).
pub fn Network::extruded(
  self : Network,
  settings : @forms.ExtrudeSettings,
  pieces : Map[String, Array[Piece]],
  tolerance : Double,
  toward : @values.Vec3?,
) -> @forms.Cage raise @forms.FormError {
  settings.validate()
  guard self.chains is [chain] else {
    refuse(
      "a Form Extrude profile is one closed loop, and these curves make \{self.chains.length()} separate runs",
    )
  }
  let paths = chain.edges.map(step => {
    let { key, points, } = self.edges[step.0]
    {
      points,
      pieces: pieces.get(key).unwrap_or([]),
      tolerance,
      forward: step.1,
    }
  })
  let built = extruded(paths, toward, settings) catch {
    why => refuse(refusal_words(why))
  }
  if built.faces.length() > @forms.MAX_EXTRUDED_FACES {
    refuse(
      "this extrusion has \{built.faces.length()} cage faces and a Form Extrude takes at most \{@forms.MAX_EXTRUDED_FACES}: use fewer segments around the profile or along the distance",
    )
  }
  let cage = {
    ..@forms.Cage::new(built.points, built.faces),
    edge_creases: built.creases.map(edge => {
      a: edge.0,
      b: edge.1,
      sharpness: SHARP,
    }),
  }
  cage.validate()
  cage
}

///|
fn refusal_words(why : Refused) -> String {
  match why {
    Source =>
      "the profile has too many points for Form Extrude, or a point that is not finite or lies beyond 100000 mm"
    MeetsItself =>
      "the profile crosses or touches itself, and a Form Extrude profile is one loop that does not: redraw it as one outline, or trim the curves where they cross"
    Tangled =>
      "the profile has too many sides beside one another to see whether it crosses itself: use fewer or simpler curves"
    Open =>
      "a Form Extrude profile is one closed loop: these curves leave it open"
    NotFlat => "a Form Extrude profile lies in one plane and encloses an area"
    Corners(corners) =>
      "the profile has \{corners} sharp corners and each takes a segment: use at least \{corners} segments, or a larger corner angle"
    Crowded =>
      "two neighbouring points of the extruded profile fall together: use fewer segments"
    Collapsed =>
      "the points of the extruded profile fall in one line at this number of segments: use more segments"
    InwardCorner =>
      "closed ends need a profile without a sharp corner that turns inward: turn Close ends off and close the Form with Fill Hole"
    NoCap =>
      "the ends of this profile cannot be closed with one grid of quads without folding: try another number of segments, or turn Close ends off and close them with Fill Hole"
  }
}
