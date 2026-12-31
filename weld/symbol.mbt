// A weld's symbol: what it says, in millimetres, apart from how a standard draws it. Ported from
// `crates/feature-weld/src/symbol_drawing.rs`.

///|
/// The elementary shapes. A groove welded from both sides has its single shape on each.
#derive(Eq, Debug)
pub(all) enum Kind {
  Fillet
  SquareButt
  SingleVButt
  SingleBevelButt
  VBroadRootButt
  BevelBroadRootButt
  SingleUButt
  SingleJButt
  FlareVButt
  FlareBevelButt
  Edge
  Plug
  Spot
  ResistanceSpot
  Seam
  ResistanceSeam
  Stake
  Stud
  Surfacing
  BackingRun
  BackingStrip
}

///|
/// Each with its name in the file and in words.
let kinds : ReadOnlyArray[(Kind, String, String)] = [
  (Fillet, "fillet", "fillet"),
  (SquareButt, "square_butt", "square butt"),
  (SingleVButt, "single_v_butt", "single-V butt"),
  (SingleBevelButt, "single_bevel_butt", "single-bevel butt"),
  (VBroadRootButt, "v_broad_root_butt", "single-V butt with broad root face"),
  (
    BevelBroadRootButt,
    "bevel_broad_root_butt",
    "single-bevel butt with broad root face",
  ),
  (SingleUButt, "single_u_butt", "single-U butt"),
  (SingleJButt, "single_j_butt", "single-J butt"),
  (FlareVButt, "flare_v_butt", "flare-V butt"),
  (FlareBevelButt, "flare_bevel_butt", "flare-bevel butt"),
  (Edge, "edge", "edge"),
  (Plug, "plug", "plug"),
  (Spot, "spot", "spot"),
  (ResistanceSpot, "resistance_spot", "resistance spot"),
  (Seam, "seam", "seam"),
  (ResistanceSeam, "resistance_seam", "resistance seam"),
  (Stake, "stake", "stake"),
  (Stud, "stud", "stud"),
  (Surfacing, "surfacing", "surfacing"),
  (BackingRun, "backing_run", "backing run"),
  (BackingStrip, "backing_strip", "backing strip"),
]

///|
fn Kind::names(self : Kind) -> (String, String) {
  for entry in kinds {
    if entry.0 == self {
      return (entry.1, entry.2)
    }
  }
  ("", "")
}

///|
fn Kind::read(value : Json) -> Kind raise Refused {
  let name = text(value)
  for entry in kinds {
    if entry.1 == name {
      return entry.0
    }
  }
  refuse(
    "unknown variant `\{name}`, expected one of \{kinds.iter().map(k => "`\{k.1}`").join(", ")}",
  )
}

///|
/// A groove weld between two edges.
fn Kind::is_butt(self : Kind) -> Bool {
  self
  is (SquareButt
  | SingleVButt
  | SingleBevelButt
  | VBroadRootButt
  | BevelBroadRootButt
  | SingleUButt
  | SingleJButt
  | FlareVButt
  | FlareBevelButt)
}

///|
/// Whether it takes one plain size: a diameter, a width or a thickness.
fn Kind::takes_nominal(self : Kind) -> Bool {
  self
  is (Edge
  | Plug
  | Spot
  | ResistanceSpot
  | Seam
  | ResistanceSeam
  | Stake
  | Stud
  | Surfacing)
}

///|
pub fn Kind::is_spot(self : Kind) -> Bool {
  self is (Spot | ResistanceSpot)
}

///|
#derive(Eq, Debug)
pub(all) enum Size {
  Leg(Double)
  Throat(Double)
  DeepPenetrationThroat(total~ : Double, nominal~ : Double)
  ButtPenetration(Double)
  UnequalLegs(first~ : Double, second~ : Double)
  Nominal(Double)
}

///|
fn Size::value(self : Size) -> Double {
  match self {
    Leg(v) | Throat(v) | ButtPenetration(v) | Nominal(v) => v
    DeepPenetrationThroat(total~, ..) => total
    UnequalLegs(first~, ..) => first
  }
}

///|
fn Size::name(self : Size) -> String {
  match self {
    Leg(_) => "leg"
    Throat(_) => "throat"
    DeepPenetrationThroat(..) => "deep penetration throat"
    ButtPenetration(_) => "butt penetration"
    UnequalLegs(..) => "first leg"
    Nominal(_) => "size"
  }
}

///|
fn Size::read(value : Json) -> Size raise Refused {
  let f = Fields::of(value, ["kind", "mm"], "Size")
  let two = (first : String, second : String, what : String) => {
    f.needed("mm", v => {
      let f = Fields::of(v, [first, second], what)
      (f.needed(first, number), f.needed(second, number))
    })
  }
  match f.needed("kind", text) {
    "leg" => Leg(f.needed("mm", number))
    "throat" => Throat(f.needed("mm", number))
    "deep_penetration_throat" => {
      let (total, nominal) = two(
        "total_mm", "nominal_mm", "variant Size::DeepPenetrationThroat",
      )
      DeepPenetrationThroat(total~, nominal~)
    }
    "butt_penetration" => ButtPenetration(f.needed("mm", number))
    "unequal_legs" => {
      let (first, second) = two(
        "first_mm", "second_mm", "variant Size::UnequalLegs",
      )
      UnequalLegs(first~, second~)
    }
    "nominal" => Nominal(f.needed("mm", number))
    other =>
      refuse(
        "unknown variant `\{other}`, expected one of `leg`, `throat`, `deep_penetration_throat`, `butt_penetration`, `unequal_legs`, `nominal`",
      )
  }
}

///|
fn Size::to_json(self : Size) -> Json {
  let of = (kind : String, mm : Json) => {
    Json::object({ "kind": Json::string(kind), "mm": mm })
  }
  match self {
    Leg(v) => of("leg", of_number(v))
    Throat(v) => of("throat", of_number(v))
    DeepPenetrationThroat(total~, nominal~) =>
      of("deep_penetration_throat", {
        "total_mm": of_number(total),
        "nominal_mm": of_number(nominal),
      })
    ButtPenetration(v) => of("butt_penetration", of_number(v))
    UnequalLegs(first~, second~) =>
      of("unequal_legs", {
        "first_mm": of_number(first),
        "second_mm": of_number(second),
      })
    Nominal(v) => of("nominal", of_number(v))
  }
}

///|
/// The mark of a weld's face.
#derive(Eq, Debug)
pub(all) enum Contour {
  Flush
  Convex
  Concave
  ToesBlended
}

///|
fn Contour::read(value : Json) -> Contour raise Refused {
  match text(value) {
    "flush" => Flush
    "convex" => Convex
    "concave" => Concave
    "toes_blended" => ToesBlended
    other =>
      refuse(
        "unknown variant `\{other}`, expected one of `flush`, `convex`, `concave`, `toes_blended`",
      )
  }
}

///|
fn Contour::name(self : Contour) -> String {
  match self {
    Flush => "flush"
    Convex => "convex"
    Concave => "concave"
    ToesBlended => "toes_blended"
  }
}

///|
/// The lengths of an intermittent weld, from middle to middle. No count: they fill the joint.
#derive(Eq, Debug)
pub(all) struct Intermittent {
  count : UInt32?
  pitch_mm : Double
}

///|
fn Intermittent::read(value : Json) -> Intermittent raise Refused {
  let f = Fields::of(value, ["count", "pitch_mm"], "Intermittent")
  {
    count: f.maybe("count", v => whole(v, "u16", 65535.0).to_uint()),
    pitch_mm: f.needed("pitch_mm", number),
  }
}

///|
fn Intermittent::to_json(self : Intermittent) -> Json {
  {
    "count": self.count.map_or(Json::null(), of_count),
    "pitch_mm": of_number(self.pitch_mm),
  }
}

///|
/// What the symbol says of one side of the joint.
#derive(Eq, Debug)
pub(all) struct SymbolSide {
  kind : Kind
  size : Size?
  /// The weld's length, or that of each length of an intermittent one.
  length_mm : Double?
  intermittent : Intermittent?
  contour : Contour?
  /// A groove's root gap, and its included angle in degrees.
  gap_mm : Double?
  angle_deg : Double?
}

///|
fn SymbolSide::plain(kind : Kind) -> SymbolSide {
  {
    kind,
    size: None,
    length_mm: None,
    intermittent: None,
    contour: None,
    gap_mm: None,
    angle_deg: None,
  }
}

///|
fn SymbolSide::read(value : Json) -> SymbolSide raise Refused {
  let f = Fields::of(
    value,
    [
      "kind", "size", "length_mm", "intermittent", "contour", "gap_mm", "angle_deg",
    ],
    "WeldSide",
  )
  {
    kind: f.needed("kind", Kind::read),
    size: f.maybe("size", Size::read),
    length_mm: f.maybe("length_mm", number),
    intermittent: f.maybe("intermittent", Intermittent::read),
    contour: f.maybe("contour", Contour::read),
    gap_mm: f.maybe("gap_mm", number),
    angle_deg: f.maybe("angle_deg", number),
  }
}

///|
fn SymbolSide::to_json(self : SymbolSide) -> Json {
  let o : Map[String, Json] = {
    "kind": Json::string(self.kind.names().0),
    "size": self.size.map_or(Json::null(), v => v.to_json()),
    "length_mm": self.length_mm.map_or(Json::null(), of_number),
    "intermittent": self.intermittent.map_or(Json::null(), v => v.to_json()),
    "contour": self.contour.map_or(Json::null(), v => Json::string(v.name())),
  }
  put(o, "gap_mm", self.gap_mm, of_number)
  put(o, "angle_deg", self.angle_deg, of_number)
  Json::object(o)
}

///|
fn invalid(ok : Bool, why : String) -> Unit raise Refused {
  if !ok {
    refuse("welding symbol: \{why}")
  }
}

///|
fn dimension(v : Double) -> Unit raise Refused {
  invalid(is_size(v), "dimension must be finite and between 1e-6 and 100000 mm")
}

///|
/// The least included angle a symbol writes, in degrees.
const LEAST_ANGLE = 0.1

///|
fn SymbolSide::check(self : SymbolSide) -> Unit raise Refused {
  if self.gap_mm is Some(gap) {
    dimension(gap)
    invalid(self.kind.is_butt(), "a root gap belongs to a groove weld")
  }
  if self.angle_deg is Some(angle) {
    invalid(
      angle >= LEAST_ANGLE && angle < 360.0,
      "an included angle must be from 0.1 to under 360 degrees",
    )
    invalid(self.kind.is_butt(), "an included angle belongs to a groove weld")
  }
  if self.size is Some(size) {
    dimension(size.value())
    if size is DeepPenetrationThroat(total~, nominal~) {
      dimension(nominal)
      invalid(
        total > nominal,
        "deep penetration throat must exceed nominal throat",
      )
    }
    if size is UnequalLegs(second~, ..) {
      dimension(second)
    }
    invalid(
      match size {
        Leg(_) | Throat(_) | DeepPenetrationThroat(..) | UnequalLegs(..) =>
          self.kind is Fillet
        ButtPenetration(_) => self.kind.is_butt()
        Nominal(_) => self.kind.takes_nominal()
      },
      "size meaning does not match weld kind",
    )
  }
  if self.length_mm is Some(length) {
    dimension(length)
  }
  if self.intermittent is Some(i) {
    invalid(
      !(self.kind is (Stud | Surfacing | BackingRun | BackingStrip)),
      "intermittent lengths are for welds laid along a joint",
    )
    invalid(
      !(i.count is Some(0..<2)),
      "intermittent count must be at least two",
    )
    dimension(i.pitch_mm)
    if self.kind.is_spot() {
      invalid(
        i.count is Some(_) && self.length_mm is None,
        "spots in series are a count and a spacing, with no length",
      )
    } else {
      guard self.length_mm is Some(length) else {
        refuse("welding symbol: pitch needs an element length")
      }
      invalid(
        i.pitch_mm >= length + LEAST_SIZE,
        "pitch must exceed element length by at least 1e-6 mm",
      )
    }
  }
}

///|
/// A symbol. With no shape on either side its tail says all.
#derive(Eq, Debug)
pub(all) struct Symbol {
  arrow_side : SymbolSide?
  other_side : SymbolSide?
  all_round : Bool
  field : Bool
  tail : String?
}

///|
pub fn Symbol::read(value : Json) -> Symbol raise Refused {
  let f = Fields::of(
    value,
    ["arrow_side", "other_side", "all_round", "field", "tail"],
    "Weld",
  )
  {
    arrow_side: f.maybe("arrow_side", SymbolSide::read),
    other_side: f.maybe("other_side", SymbolSide::read),
    all_round: f.needed("all_round", flag),
    field: f.needed("field", flag),
    tail: f.maybe("tail", text),
  }
}

///|
pub fn Symbol::to_json(self : Symbol) -> Json {
  {
    "arrow_side": self.arrow_side.map_or(Json::null(), v => v.to_json()),
    "other_side": self.other_side.map_or(Json::null(), v => v.to_json()),
    "all_round": Json::boolean(self.all_round),
    "field": Json::boolean(self.field),
    "tail": or_null(self.tail),
  }
}

///|
pub fn Symbol::check(self : Symbol) -> Unit raise Refused {
  invalid(
    self.arrow_side is Some(_) ||
    self.other_side is Some(_) ||
    self.tail is Some(_),
    "a note needs a weld kind or a tail",
  )
  for side in [self.arrow_side, self.other_side] {
    guard side is Some(side) else { continue }
    side.check()
    invalid(
      !(self.all_round && side.intermittent is Some(_)),
      "all-round and intermittent are not combined in this subset",
    )
  }
  if self.tail is Some(tail) {
    invalid(
      bytes(tail) <= LONGEST_TAIL && trimmed(tail) != "",
      "tail must contain text and be at most 512 bytes",
    )
    invalid(
      is_plain_line(tail),
      "tail must be a plain single line without controls or invisible formatting",
    )
  }
  if self.arrow_side is Some(a) &&
    self.other_side is Some(b) &&
    (a.intermittent is Some(_) || b.intermittent is Some(_)) {
    invalid(
      a.intermittent is Some(_) && b.intermittent is Some(_),
      "continuous and intermittent welds on opposite sides are not supported",
    )
    invalid(
      a.intermittent == b.intermittent && a.length_mm == b.length_mm,
      "two-sided intermittent fillets must have matching chain spacing",
    )
  }
}

///|
/// The longest tail, in bytes.
const LONGEST_TAIL = 512

///|
/// Writes a groove's root gap and included angles on its signs, to a tenth. The other side takes
/// the arrow side's angle where it has none.
fn Symbol::marked(
  self : Symbol,
  gap : Double?,
  arrow : Double?,
  other : Double?,
) -> Symbol {
  let tenth = (v : Double?) => {
    match v {
      Some(v) => {
        let v = (v * 10.0).round() / 10.0
        if finite(v) && v >= LEAST_ANGLE {
          Some(v)
        } else {
          None
        }
      }
      None => None
    }
  }
  let mark = (side : SymbolSide?, angle : Double?) => {
    match side {
      Some(side) if side.kind.is_butt() =>
        Some({ ..side, gap_mm: tenth(gap), angle_deg: angle, })
      side => side
    }
  }
  let arrow = tenth(arrow)
  {
    ..self,
    arrow_side: mark(self.arrow_side, arrow),
    other_side: mark(
      self.other_side,
      match tenth(other) {
        None => arrow
        own => own
      },
    ),
  }
}

///|
/// What the symbol says, in words, with every value in full.
pub fn Symbol::shown(self : Symbol) -> String raise Refused {
  self.check()
  let way = if self.arrow_side is Some(_) && self.other_side is Some(_) {
    "chain"
  } else {
    "intermittent"
  }
  let parts = []
  for entry in [("arrow", self.arrow_side), ("other", self.other_side)] {
    guard entry is (name, Some(s)) else { continue }
    let text = StringBuilder()
    text.write_string("\{name}: \{s.kind.names().1}")
    if s.size is Some(size) {
      text.write_string(", \{size.name()}=\{shown(size.value())} mm")
      if size is DeepPenetrationThroat(nominal~, ..) {
        text.write_string(", nominal throat=\{shown(nominal)} mm")
      }
      if size is UnequalLegs(second~, ..) {
        text.write_string(", second leg=\{shown(second)} mm")
      }
    }
    if s.gap_mm is Some(gap) {
      text.write_string(", root gap=\{shown(gap)} mm")
    }
    if s.angle_deg is Some(angle) {
      text.write_string(", included angle=\{shown(angle)} degrees")
    }
    if s.length_mm is Some(length) {
      text.write_string(", length=\{shown(length)} mm")
    }
    if s.intermittent is Some(i) {
      if i.count is Some(n) {
        text.write_string(", \{way} count=\{n}")
      }
      text.write_string(", \{way} pitch=\{shown(i.pitch_mm)} mm")
    }
    if s.contour is Some(contour) {
      text.write_string(
        match contour {
          Flush => ", flat/flush face"
          Convex => ", convex"
          Concave => ", concave"
          ToesBlended => ", toes blended smoothly"
        },
      )
    }
    parts.push(text.to_string())
  }
  if self.all_round {
    parts.push("all round")
  }
  if self.field {
    parts.push("field")
  }
  if self.tail is Some(tail) {
    parts.push("tail=\{Json::string(tail).stringify()}")
  }
  parts.join("; ")
}

///|
/// A number as Rust's `{}` prints it: in full, a whole one without `.0`.
fn shown(x : Double) -> String {
  let sign = if x < 0.0 || (x == 0.0 && 1.0 / x < 0.0) { "-" } else { "" }
  let text = x.abs().to_string()
  guard text.split_once("e") is Some((mantissa, power)) else {
    return sign + text
  }
  let power = @string.parse_int(power) catch { _ => return sign + text }
  let (whole, fraction) = mantissa.split_once(".").unwrap_or((mantissa, ""))
  let digits = "\{whole}\{fraction}"
  let point = whole.length() + power
  if point <= 0 {
    "\{sign}0.\{"0".repeat(-point)}\{digits}"
  } else if point >= digits.length() {
    "\{sign}\{digits}\{"0".repeat(point - digits.length())}"
  } else {
    "\{sign}\{digits[:point]}.\{digits[point:]}"
  }
}
