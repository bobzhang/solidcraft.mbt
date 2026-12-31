// What a weld is made with: the values saved for it, read and written as the original does.

///|
/// Lengths are in millimetres, density in kg/m³. Written with `to_json`, a value that says nothing
/// is left out where the original leaves it out.
#derive(Eq, Debug)
pub(all) struct Settings {
  /// One of `types`.
  weld_type : String
  symbol_standard : String
  groove : String
  penetration : String
  root : String
  tack_mode : String
  root_gap : Double?
  add_fillet : Bool
  /// What was picked, by group, in the order of the groups' names.
  picks : Map[String, Array[Pick]]
  /// Sizes in millimetres (`n` a count), by name in order.
  size : Map[String, Double]
  face : String
  /// The face of a fillet's second half, where the halves differ.
  face2 : String?
  size_by_leg : Bool
  blend_toes : Bool
  sheet_picked : Bool
  tangent_chain : Bool
  /// The lengths of an intermittent weld.
  spans : Spans?
  both_sides : Bool
  staggered : Bool
  sharp_mitre : Bool
  wrap_corners : Bool
  /// How the bead turns its path's corners; empty: as its type does.
  corners : String
  /// Corners that turn another way.
  corners_at : Array[CornerAt]
  merge_crossing : Bool
  different_halves : Bool
  field_weld : Bool
  all_around : Bool
  /// The all-around mark isn't set by itself.
  all_around_kept_off : Bool
  passes_shown : Bool
  /// Passes in each layer, the root first.
  passes : Array[UInt32]
  /// The most a layer of passes is high.
  pass_height : Double?
  passes_vertical : Bool
  penetration_shown : Bool
  side : String
  ends : String
  /// The last end, where it differs from the first.
  last_end : String?
  /// ISO 4063 text, such as 135.
  process : String?
  spot_look : String
  nugget_depth : Double?
  reference_plane : String
  density : Double?
  overlap : Double?
  /// The user's own bands, by deviation.
  tolerances : Map[String, Double]
  position : String?
  quality : String?
  wps : String?
  ndt : Ndt?
  tail_text : String?
  filler : String?
  treatment : Treatment?
  plain_texture : Bool
  bead_colour : (Byte, Byte, Byte)?
  spots_grouped : Bool
  symbol_look : Look?
  /// The part of its joint it runs along, as fractions.
  stretch : (Double, Double)?
  /// Which of the runs of its two faces it lies on, and of how many.
  contact : (UInt64, UInt64)?
  /// The other side's own weld, where the two differ.
  other_side : OtherSide?
  /// Where on its path it starts, and how long it is.
  extent : (Double, Double)?
  /// Lengths of an intermittent weld set on their own.
  sections : Array[Section]
  /// Sketch curves in place of picks.
  path : Path?
  angle : Double?
  root_face : Double?
  root_radius : Double?
  flip_up : Bool
}

///|
let setting_names : ReadOnlyArray[String] = [
  "weld_type", "symbol_standard", "groove", "penetration", "root", "tack_mode", "root_gap",
  "add_fillet", "picks", "size", "face", "face2", "size_by_leg", "blend_toes", "sheet_picked",
  "tangent_chain", "spans", "both_sides", "staggered", "sharp_mitre", "wrap_corners",
  "corners", "corners_at", "merge_crossing", "different_halves", "field_weld", "all_around",
  "all_around_kept_off", "passes_shown", "passes", "pass_height", "passes_vertical",
  "penetration_shown", "side", "ends", "last_end", "process", "spot_look", "nugget_depth",
  "reference_plane", "density", "overlap", "tolerances", "position", "quality", "wps",
  "ndt", "tail_text", "filler", "treatment", "plain_texture", "bead_colour", "spots_grouped",
  "symbol_look", "stretch", "contact", "other_side", "extent", "sections", "path",
  "angle", "root_face", "root_radius", "flip_up",
]

///|
pub fn Settings::default() -> Settings {
  {
    weld_type: "fillet",
    symbol_standard: "iso2553_2019_a",
    groove: "v",
    penetration: "full",
    root: "as_welded",
    tack_mode: "pitch",
    root_gap: None,
    add_fillet: false,
    picks: Map([]),
    size: { "a": 3.0 },
    face: "convex",
    face2: None,
    size_by_leg: false,
    blend_toes: false,
    sheet_picked: false,
    tangent_chain: false,
    spans: None,
    both_sides: false,
    staggered: false,
    sharp_mitre: false,
    wrap_corners: false,
    corners: "",
    corners_at: [],
    merge_crossing: true,
    different_halves: false,
    field_weld: false,
    all_around: false,
    all_around_kept_off: false,
    passes_shown: false,
    passes: [],
    pass_height: None,
    passes_vertical: false,
    penetration_shown: false,
    side: "arrow",
    ends: "square",
    last_end: None,
    process: None,
    spot_look: "marks",
    nugget_depth: None,
    reference_plane: "sketch",
    density: None,
    overlap: None,
    tolerances: Map([]),
    position: None,
    quality: None,
    wps: None,
    ndt: None,
    tail_text: None,
    filler: None,
    treatment: None,
    plain_texture: false,
    bead_colour: None,
    spots_grouped: false,
    symbol_look: None,
    stretch: None,
    contact: None,
    other_side: None,
    extent: None,
    sections: [],
    path: None,
    angle: None,
    root_face: None,
    root_radius: None,
    flip_up: false,
  }
}

///|
pub fn Settings::read(value : Json) -> Settings raise Refused {
  let f = Fields::of(value, setting_names, "WeldSettings")
  let usual = Settings::default()
  {
    weld_type: f.value("weld_type", text, usual.weld_type),
    symbol_standard: f.value("symbol_standard", text, usual.symbol_standard),
    groove: f.value("groove", text, usual.groove),
    penetration: f.value("penetration", text, usual.penetration),
    root: f.value("root", text, usual.root),
    tack_mode: f.value("tack_mode", text, usual.tack_mode),
    root_gap: f.maybe("root_gap", number),
    add_fillet: f.value("add_fillet", flag, usual.add_fillet),
    picks: f.value("picks", read_picks, usual.picks),
    size: f.value("size", sizes, usual.size),
    face: f.value("face", text, usual.face),
    face2: f.maybe("face2", text),
    size_by_leg: f.value("size_by_leg", flag, usual.size_by_leg),
    blend_toes: f.value("blend_toes", flag, usual.blend_toes),
    sheet_picked: f.value("sheet_picked", flag, usual.sheet_picked),
    tangent_chain: f.value("tangent_chain", flag, usual.tangent_chain),
    spans: f.maybe("spans", Spans::read),
    both_sides: f.value("both_sides", flag, usual.both_sides),
    staggered: f.value("staggered", flag, usual.staggered),
    sharp_mitre: f.value("sharp_mitre", flag, usual.sharp_mitre),
    wrap_corners: f.value("wrap_corners", flag, usual.wrap_corners),
    corners: f.value("corners", text, usual.corners),
    corners_at: f.value("corners_at", of_list(CornerAt::read), usual.corners_at),
    merge_crossing: f.value("merge_crossing", flag, usual.merge_crossing),
    different_halves: f.value("different_halves", flag, usual.different_halves),
    field_weld: f.value("field_weld", flag, usual.field_weld),
    all_around: f.value("all_around", flag, usual.all_around),
    all_around_kept_off: f.value(
      "all_around_kept_off",
      flag,
      usual.all_around_kept_off,
    ),
    passes_shown: f.value("passes_shown", flag, usual.passes_shown),
    passes: f.value("passes", of_list(count), usual.passes),
    pass_height: f.maybe("pass_height", number),
    passes_vertical: f.value("passes_vertical", flag, usual.passes_vertical),
    penetration_shown: f.value(
      "penetration_shown",
      flag,
      usual.penetration_shown,
    ),
    side: f.value("side", text, usual.side),
    ends: f.value("ends", text, usual.ends),
    last_end: f.maybe("last_end", text),
    process: f.maybe("process", text),
    spot_look: f.value("spot_look", text, usual.spot_look),
    nugget_depth: f.maybe("nugget_depth", number),
    reference_plane: f.value("reference_plane", text, usual.reference_plane),
    density: f.maybe("density", number),
    overlap: f.maybe("overlap", number),
    tolerances: f.value("tolerances", sizes, usual.tolerances),
    position: f.maybe("position", text),
    quality: f.maybe("quality", text),
    wps: f.maybe("wps", text),
    ndt: f.maybe("ndt", Ndt::read),
    tail_text: f.maybe("tail_text", text),
    filler: f.maybe("filler", text),
    treatment: f.maybe("treatment", Treatment::read),
    plain_texture: f.value("plain_texture", flag, usual.plain_texture),
    bead_colour: f.maybe("bead_colour", colour),
    spots_grouped: f.value("spots_grouped", flag, usual.spots_grouped),
    symbol_look: f.maybe("symbol_look", Look::read),
    stretch: f.maybe("stretch", pair),
    contact: f.maybe("contact", places),
    other_side: f.maybe("other_side", OtherSide::read),
    extent: f.maybe("extent", pair),
    sections: f.value("sections", of_list(Section::read), usual.sections),
    path: f.maybe("path", Path::read),
    angle: f.maybe("angle", number),
    root_face: f.maybe("root_face", number),
    root_radius: f.maybe("root_radius", number),
    flip_up: f.value("flip_up", flag, usual.flip_up),
  }
}

///|
pub fn Settings::to_json(self : Settings) -> Json {
  let o : Map[String, Json] = Map([])
  o["weld_type"] = Json::string(self.weld_type)
  o["symbol_standard"] = Json::string(self.symbol_standard)
  o["groove"] = Json::string(self.groove)
  o["penetration"] = Json::string(self.penetration)
  o["root"] = Json::string(self.root)
  o["tack_mode"] = Json::string(self.tack_mode)
  o["root_gap"] = match self.root_gap {
    Some(v) => of_number(v)
    None => Json::null()
  }
  o["add_fillet"] = Json::boolean(self.add_fillet)
  o["picks"] = of_picks(self.picks)
  o["size"] = of_sizes(self.size)
  o["face"] = Json::string(self.face)
  put(o, "face2", self.face2, v => Json::string(v))
  o["size_by_leg"] = Json::boolean(self.size_by_leg)
  o["blend_toes"] = Json::boolean(self.blend_toes)
  o["sheet_picked"] = Json::boolean(self.sheet_picked)
  o["tangent_chain"] = Json::boolean(self.tangent_chain)
  o["spans"] = match self.spans {
    Some(v) => v.to_json()
    None => Json::null()
  }
  o["both_sides"] = Json::boolean(self.both_sides)
  o["staggered"] = Json::boolean(self.staggered)
  o["sharp_mitre"] = Json::boolean(self.sharp_mitre)
  o["wrap_corners"] = Json::boolean(self.wrap_corners)
  if self.corners != "" {
    o["corners"] = Json::string(self.corners)
  }
  if !self.corners_at.is_empty() {
    o["corners_at"] = to_list(CornerAt::to_json)(self.corners_at)
  }
  o["merge_crossing"] = Json::boolean(self.merge_crossing)
  o["different_halves"] = Json::boolean(self.different_halves)
  o["field_weld"] = Json::boolean(self.field_weld)
  o["all_around"] = Json::boolean(self.all_around)
  if self.all_around_kept_off {
    o["all_around_kept_off"] = true
  }
  o["passes_shown"] = Json::boolean(self.passes_shown)
  if !self.passes.is_empty() {
    o["passes"] = to_list(of_count)(self.passes)
  }
  put(o, "pass_height", self.pass_height, of_number)
  if self.passes_vertical {
    o["passes_vertical"] = true
  }
  o["penetration_shown"] = Json::boolean(self.penetration_shown)
  o["side"] = Json::string(self.side)
  o["ends"] = Json::string(self.ends)
  put(o, "last_end", self.last_end, v => Json::string(v))
  o["process"] = match self.process {
    Some(v) => Json::string(v)
    None => Json::null()
  }
  o["spot_look"] = Json::string(self.spot_look)
  put(o, "nugget_depth", self.nugget_depth, of_number)
  o["reference_plane"] = Json::string(self.reference_plane)
  o["density"] = match self.density {
    Some(v) => of_number(v)
    None => Json::null()
  }
  o["overlap"] = match self.overlap {
    Some(v) => of_number(v)
    None => Json::null()
  }
  if !self.tolerances.is_empty() {
    o["tolerances"] = of_sizes(self.tolerances)
  }
  put(o, "position", self.position, v => Json::string(v))
  put(o, "quality", self.quality, v => Json::string(v))
  put(o, "wps", self.wps, v => Json::string(v))
  put(o, "ndt", self.ndt, v => v.to_json())
  put(o, "tail_text", self.tail_text, v => Json::string(v))
  put(o, "filler", self.filler, v => Json::string(v))
  put(o, "treatment", self.treatment, v => v.to_json())
  if self.plain_texture {
    o["plain_texture"] = true
  }
  put(o, "bead_colour", self.bead_colour, of_colour)
  if self.spots_grouped {
    o["spots_grouped"] = true
  }
  put(o, "symbol_look", self.symbol_look, v => v.to_json())
  put(o, "stretch", self.stretch, of_pair)
  put(o, "contact", self.contact, of_places)
  put(o, "other_side", self.other_side, v => v.to_json())
  put(o, "extent", self.extent, of_pair)
  if !self.sections.is_empty() {
    o["sections"] = to_list(Section::to_json)(self.sections)
  }
  put(o, "path", self.path, v => v.to_json())
  put(o, "angle", self.angle, of_number)
  put(o, "root_face", self.root_face, of_number)
  put(o, "root_radius", self.root_radius, of_number)
  if self.flip_up {
    o["flip_up"] = true
  }
  Json::object(o)
}
