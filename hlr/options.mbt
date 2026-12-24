// The options and the results of `solidcore-hlr/src/hlr.rs`.

///|
/// What hidden lines draw and how much work they may do.
pub(all) struct Options {
  /// Draw edges between tangent faces (seams are never drawn).
  tangent_edges : Bool
  /// Also handle freeform faces: contoured silhouettes and seeded ray tests, slow and ill-conditioned
  /// where a face is seen nearly edge-on.
  freeform : Bool
  /// Boundary samples per curve piece when trimming faces, 1 to `MAX_TRIM_SAMPLES`.
  trim_samples : Int32
  /// Most curves (drawable edges and silhouette pieces) in the whole scene.
  max_tracks : Int32
  /// Most visibility rays in the whole call.
  max_rays : Int32
}

///|
/// Most placements in one scene, and curves unless the options say otherwise.
const MAX_ITEMS : Int32 = 100_000

///|
/// Most boundary samples per curve piece.
const MAX_TRIM_SAMPLES : Int32 = 4096

///|
/// Largest coordinate of a placed body in the scene (mm).
const MAX_COORDINATE : Double = 1.0e12

///|
/// Tangent edges drawn, freeform faces left out.
pub fn Options::new() -> Options {
  {
    tangent_edges: true,
    freeform: false,
    trim_samples: 256,
    max_tracks: MAX_ITEMS,
    max_rays: 20_000_000,
  }
}

///|
/// Whether a piece is seen.
#derive(Eq, Debug)
pub(all) enum Visibility {
  Visible
  /// Behind a face.
  Hidden
  /// Not decided: it may be hidden.
  Uncertain
}

///|
/// What a drawn line draws.
#derive(Eq, Debug)
pub(all) enum Source {
  /// An edge of the body, and whether it joins two faces tangentially.
  Edge(edge~ : Int32, tangent~ : Bool)
  /// The silhouette of the faces on one surface; `face` is the first of them.
  Silhouette(face~ : Int32)
}

///|
/// A piece of a drawn line between the points where its visibility can change.
pub struct Piece {
  /// Parameter range on the source curve.
  mut t : (Double, Double)
  visibility : Visibility
  /// Drawn by another piece: a hidden or uncertain piece lying on a visible one, or a duplicate.
  mut covered : Bool
  /// The piece on screen (mm): lines and conic arcs where the projection is exact, chords otherwise.
  mut geometry : Array[@values.Seg2]
  /// How exactly `geometry` stands for the projected curve.
  mut accuracy : CurveAccuracy
  /// Exact points along the piece.
  priv mut points : Array[Pair]
  /// Largest distance between the projected curve and the chords joining `points`.
  priv mut sag : Double
}

///|
/// One drawn curve: an edge or a silhouette of one placement, in pieces in order along it.
pub struct Line {
  /// Index into the scene's placements.
  placement : Int32
  source : Source
  mut pieces : Array[Piece]
}

///|
/// A face left out of the supported subset, and why.
#derive(Eq, Debug)
pub struct Unsupported {
  placement : Int32
  face : Int32
  reason : String
}

///|
/// What a drawing took.
pub struct Stats {
  /// Curves drawn: edges and silhouette pieces.
  mut tracks : Int32
  mut silhouettes : Int32
  /// Crossings of projected curves found.
  mut crossings : Int32
  mut pieces : Int32
  mut uncertain_pieces : Int32
  /// Uncertain pieces not covered by a coincident visible piece.
  mut uncertain_uncovered : Int32
  mut covered_pieces : Int32
  /// Visibility changes found inside a piece by sampling, not at a computed crossing.
  mut unexpected_transitions : Int32
  /// Visibility rays cast.
  mut rays : Int32
}

///|
fn Stats::new() -> Stats {
  {
    tracks: 0,
    silhouettes: 0,
    crossings: 0,
    pieces: 0,
    uncertain_pieces: 0,
    uncertain_uncovered: 0,
    covered_pieces: 0,
    unexpected_transitions: 0,
    rays: 0,
  }
}

///|
/// A scene's hidden-line drawing.
pub struct Drawing {
  lines : Array[Line]
  /// Faces outside the supported subset: their silhouettes are missing and what they could hide is
  /// uncertain.
  unsupported : Array[Unsupported]
  stats : Stats
}
