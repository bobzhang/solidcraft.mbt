// The numbers asked of a splined shaft and its hub, and the teeth they make. Ported from
// `crates/feature-shaft-spline/src/shaft_spline.rs`.

///|
#derive(Eq, Debug)
pub(all) enum Kind {
  Involute
  Straight
  Serration
}

///|
#derive(Eq, Debug)
pub(all) enum Make {
  Shaft
  Hub
  Both
}

///|
#derive(Eq, Debug)
pub(all) enum Corner {
  Plain
  Chamfered
  Rounded
}

///|
/// What is asked for. Lengths are in mm and angles in degrees; an addendum, a dedendum, the root
/// fillet and the profile shift are in modules.
#derive(Eq, Debug)
pub(all) struct Numbers {
  kind : Kind
  make : Make
  teeth : Int32
  length : Double
  modul : Double?
  pressure_angle : Double?
  addendum : Double?
  dedendum : Double?
  root_fillet : Double?
  profile_shift : Double?
  thinning : Double?
  hub_addendum : Double?
  tip_clearance : Double?
  form_clearance : Double?
  major_diameter : Double?
  minor_diameter : Double?
  tooth_width : Double?
  flank_angle : Double?
  root_round : Double?
  tip_corner : Corner
  tip_size : Double?
  major_clearance : Double?
  minor_clearance : Double?
  hub_tip_round : Double?
  side_clearance : Double?
  hub_root_round : Double?
  hub_diameter : Double?
  master : Form?
  master_angle : Double?
  cutter_diameter : Double?
  end_chamfer : Double?
  entry_chamfer : Double?
  end_chamfer_distance2 : Double?
  end_chamfer_angle : Double?
  entry_chamfer_distance2 : Double?
  entry_chamfer_angle : Double?
}

///|
/// Nothing given but the kind, what to make, the teeth and the length.
pub fn Numbers::new(
  kind : Kind,
  make : Make,
  teeth : Int32,
  length : Double,
) -> Numbers {
  {
    kind,
    make,
    teeth,
    length,
    modul: None,
    pressure_angle: None,
    addendum: None,
    dedendum: None,
    root_fillet: None,
    profile_shift: None,
    thinning: None,
    hub_addendum: None,
    tip_clearance: None,
    form_clearance: None,
    major_diameter: None,
    minor_diameter: None,
    tooth_width: None,
    flank_angle: None,
    root_round: None,
    tip_corner: Plain,
    tip_size: None,
    major_clearance: None,
    minor_clearance: None,
    hub_tip_round: None,
    side_clearance: None,
    hub_root_round: None,
    hub_diameter: None,
    master: None,
    master_angle: None,
    cutter_diameter: None,
    end_chamfer: None,
    entry_chamfer: None,
    end_chamfer_distance2: None,
    end_chamfer_angle: None,
    entry_chamfer_distance2: None,
    entry_chamfer_angle: None,
  }
}

///|
/// How far a chamfer reaches along the axis and across the end (mm).
#derive(Eq, Debug)
pub(all) struct Chamfer {
  axial : Double
  radial : Double
}

///|
/// A tooth and its angle (rad).
#derive(Eq, Debug)
pub struct SpacedTooth {
  tooth : Int32
  angle : Double
}

///|
/// What the teeth come out as (mm, degrees).
#derive(Eq, Debug)
pub struct Made {
  teeth : Int32
  shaft_major_diameter : Double
  shaft_minor_diameter : Double
  hub_major_diameter : Double
  hub_minor_diameter : Double
  pitch_diameter : Double?
  base_diameter : Double?
  form_diameter : Double?
  undercut : Bool?
  /// Where the flanks of a serration would meet.
  sharp_tip_diameter : Double?
  side_clearance_each : Double
  tip_gap : Double
  root_gap : Double
  form_gap : Double?
  turning_play : Double
  /// In how many positions the hub goes on.
  positions : Int32
  master_tooth : Int32?
  master_turn : Double?
  flank_tolerance : Double?
}

///|
/// The teeth of a shaft and its hub and where they sit.
#derive(Eq, Debug)
pub struct Plan {
  pair : Pair
  made : Made
  master : MasterSpline?
  /// From one tooth to the next (rad).
  tooth_pitch : Double
  /// The angle of a tooth far from the mark (rad).
  tooth_at : Double
  end_chamfer : Chamfer?
  entry_chamfer : Chamfer?
  /// The middle of a space of the shaft and of a tooth of the hub, for the seam of a blank.
  shaft_seam : Double
  hub_seam : Double
  /// The teeth with a space on either side.
  spaced_teeth : Array[SpacedTooth]
}

///|
/// The shortest teeth (mm).
const LEAST_LENGTH : Double = 1.0e-3

///|
/// The thinnest rim around a hub's teeth, as a share of their depth.
const LEAST_RIM : Double = 0.5

///|
/// Which number of the request a refusal is about: by the name of the number, and by the reason.
priv struct Table {
  numbers : Array[(String, Quantity)]
  reasons : Array[(Why, Quantity)]
}

///|
let involute_shaft : Table = {
  numbers: [
    ("module", Module),
    ("teeth", Teeth),
    ("pressure angle", PressureAngle),
    ("addendum", Addendum),
    ("dedendum", Dedendum),
    ("profile shift", ProfileShift),
    ("tool tip radius", RootFillet),
    ("thinning", Thinning),
    (FILLET_SEPARATION, RootFillet),
  ],
  reasons: [
    (PointedBelowTip, Addendum),
    (NoFlankLeft, Addendum),
    (TipRoundsOverlap, RootFillet),
    (RootAboveTipRound, RootFillet),
    (FilletsCross, RootFillet),
    (FilletMissesFlank, RootFillet),
    (CutThrough, ProfileShift),
    (RootInsideAxis, Dedendum),
    (ToothThickness, Thinning),
  ],
}

///|
let involute_fit : Table = {
  numbers: [
    ("side clearance", SideClearance),
    ("hub addendum", HubAddendum),
    ("tip clearance", TipClearance),
    ("form clearance", FormClearance),
    ("fillet radius", HubRootRound),
    ("space width", SideClearance),
    ("minor radius", HubAddendum),
    ("major radius", TipClearance),
  ],
  reasons: [
    (HubReachesFillet, HubAddendum),
    (HubRoundsReachTips, HubRootRound),
    (SpacesAsWideAsPitch, SideClearance),
    (TipsBelowBase, HubAddendum),
    (RootsInsideRound, HubRootRound),
    (SpacesMeetAtTips, SideClearance),
    (RootRoundsOverlap, HubRootRound),
  ],
}

///|
let straight_numbers : Array[(String, Quantity)] = [
  ("teeth", Teeth),
  ("major diameter", MajorDiameter),
  ("minor diameter", MinorDiameter),
  ("tooth width", ToothWidth),
  ("flank angle", FlankAngle),
  ("root round", RootRound),
  ("chamfer size", TipSize),
  ("tip round radius", TipSize),
]

///|
fn straight_shaft(width : Quantity) -> Table {
  {
    numbers: straight_numbers,
    reasons: [
      (FlankMissesCircles, width),
      (ChamferTooLarge, TipSize),
      (MajorRoundTooLarge, TipSize),
      (MinorRoundTooLarge, RootRound),
      (TipCornersMeet, TipSize),
      (TeethMeetAtRoot, width),
      (NoStraightFlank, TipSize),
      (MinorNotSmaller, MinorDiameter),
    ],
  }
}

///|
let straight_fit : Table = {
  numbers: [
    ("side clearance", SideClearance),
    ("major clearance", MajorClearance),
    ("minor clearance", MinorClearance),
    ("hub root round", HubRootRound),
    ("hub tip round", HubTipRound),
    ("space width", SideClearance),
    ("root round", HubRootRound),
    ("tip round", HubTipRound),
  ],
  reasons: [
    (MinorClearanceTooLarge, MinorClearance),
    (HubRootRoundsTooClose, HubRootRound),
    (HubTipsTooClose, HubTipRound),
    (HubRootRoundsMeet, HubRootRound),
    (HubTeethTooNarrow, SideClearance),
    (MajorRoundTooLarge, HubRootRound),
    (MinorRoundTooLarge, HubTipRound),
    (NoStraightFlank, HubRootRound),
    (FlankMissesCircles, SideClearance),
    (TeethMeetAtRoot, SideClearance),
    (TurnsFreely, SideClearance),
  ],
}

///|
/// The refusal with the number of the request to blame, from the first table that knows it.
fn blamed(tables : Array[Table], e : Failure) -> Failure {
  let number = (what : String) => {
    for table in tables {
      for entry in table.numbers {
        if entry.0 == what {
          return Some(entry.1)
        }
      }
    }
    None
  }
  let reason = (why : Why) => {
    for table in tables {
      for entry in table.reasons {
        if entry.0 == why {
          return Some(entry.1)
        }
      }
    }
    None
  }
  match e {
    OutOfRange(what~, value~, above~, up_to~) =>
      Refused(Number(quantity=number(what), what~, value~, above~, up_to~))
    Invalid(why) => Refused(Reason(quantity=reason(why), why~))
    NotProved(what~, asked~, reached~) =>
      Refused(Unproved(quantity=number(what), what~, asked~, reached~))
    Refused(_) => e
  }
}

///|
fn[T] blaming(
  tables : Array[Table],
  f : () -> T raise Failure,
) -> T raise Failure {
  f() catch {
    e => raise blamed(tables, e)
  }
}

///|
fn number(value : Double?, quantity : Quantity) -> Double? raise Failure {
  if value is Some(x) && !is_finite(x) {
    raise Refused(NotANumber(quantity))
  }
  value
}

///|
fn number_or(
  value : Double?,
  quantity : Quantity,
  default : Double,
) -> Double raise Failure {
  number(value, quantity).unwrap_or(default)
}

///|
fn required(
  value : Double?,
  quantity : Quantity,
  unit : Measure,
) -> Double raise Failure {
  guard number(value, quantity) is Some(x) else {
    raise Refused(Required(quantity, unit))
  }
  x
}

///|
fn involute_teeth(n : Numbers) -> (Pair, Made) raise Failure {
  let modul = required(n.modul, Module, Mm)
  let shaft : External = {
    modul,
    teeth: n.teeth,
    pressure_angle: number_or(n.pressure_angle, PressureAngle, 30.0),
    addendum: number_or(n.addendum, Addendum, 0.5),
    dedendum: number_or(n.dedendum, Dedendum, 0.85),
    shift: number_or(n.profile_shift, ProfileShift, 0.0),
    tool_tip_radius: number_or(n.root_fillet, RootFillet, 0.4),
    thinning: number_or(n.thinning, Thinning, 0.0),
  }
  let fit : InvoluteFit = {
    side_clearance: required(
      n.side_clearance,
      SideClearance,
      MmBothSidesOnPitch,
    ),
    hub_addendum: number_or(n.hub_addendum, HubAddendum, 0.5),
    tip_clearance: required(n.tip_clearance, TipClearance, Mm),
    hub_fillet_radius: number_or(n.hub_root_round, HubRootRound, 0.0),
    form_clearance: number_or(n.form_clearance, FormClearance, 0.0),
  }
  let of_shaft = [involute_shaft]
  let of_both = [involute_fit, involute_shaft]
  let radii = blaming(of_shaft, () => shaft.radii())
  let within = clamped(modul * 5.0e-4, 1.0e-6, 1.0e-2)
  let shaft_outline = blaming(of_shaft, () => {
    shaft.outline(within * SOURCE_SHARE)
  })
  let hub = blaming(of_both, () => shaft.hub(fit))
  let hub_outline = blaming(of_both, () => hub.outline(within * SOURCE_SHARE))
  let pair : Pair = {
    shaft: blaming(of_shaft, () => shaft_outline.fitted(within)),
    hub: blaming(of_both, () => hub_outline.fitted(within)),
  }
  let { pitch, base, tip, root, form, undercut, .. } = radii
  (
    pair,
    {
      teeth: n.teeth,
      shaft_major_diameter: 2.0 * tip,
      shaft_minor_diameter: 2.0 * root,
      hub_major_diameter: 2.0 * hub.major_radius,
      hub_minor_diameter: 2.0 * hub.minor_radius,
      pitch_diameter: Some(2.0 * pitch),
      base_diameter: Some(2.0 * base),
      form_diameter: Some(2.0 * form),
      undercut: Some(undercut),
      sharp_tip_diameter: None,
      side_clearance_each: fit.side_clearance / 2.0,
      tip_gap: hub.major_radius - tip,
      root_gap: hub.minor_radius - root,
      form_gap: Some(hub.minor_radius - form),
      turning_play: degrees(fit.side_clearance / (2.0 * pitch)),
      positions: n.teeth,
      master_tooth: None,
      master_turn: None,
      flank_tolerance: Some(within),
    },
  )
}

///|
fn straight_teeth(n : Numbers) -> (Pair, Made) raise Failure {
  let major = required(n.major_diameter, MajorDiameter, Mm)
  let minor = required(n.minor_diameter, MinorDiameter, Mm)
  let root_round = number_or(n.root_round, RootRound, 0.0)
  let tip : TipCorner = match n.tip_corner {
    Plain => Plain
    Chamfered => Chamfer(required(n.tip_size, TipSize, MmDownTheFlank))
    Rounded => Round(required(n.tip_size, TipSize, MmRoundRadius))
  }
  let fit : StraightFit = {
    side_clearance: required(
      n.side_clearance,
      SideClearance,
      MmEachSideSquareToFlanks,
    ),
    major_clearance: required(n.major_clearance, MajorClearance, Mm),
    minor_clearance: required(n.minor_clearance, MinorClearance, Mm),
    hub_root_round: number_or(n.hub_root_round, HubRootRound, 0.0),
    hub_tip_round: number_or(n.hub_tip_round, HubTipRound, 0.0),
  }
  let tolerance = clamped((major - minor).abs() * 5.0e-4, 1.0e-6, 1.0)
  let table = straight_shaft(
    if n.kind == Straight {
      ToothWidth
    } else {
      FlankAngle
    },
  )
  let of_shaft = [table]
  let of_both = [straight_fit, table]
  let mut sharp_tip_diameter : Double? = None
  let shaft = if n.kind == Straight {
    let teeth : StraightTeeth = {
      teeth: n.teeth,
      major_diameter: major,
      minor_diameter: minor,
      tooth_width: required(n.tooth_width, ToothWidth, Mm),
      root_round,
      tip,
    }
    blaming(of_shaft, () => teeth.profile())
  } else {
    let teeth : Serration = {
      teeth: n.teeth,
      major_diameter: major,
      minor_diameter: minor,
      flank_angle: number_or(n.flank_angle, FlankAngle, 90.0),
      tip,
      root_round,
    }
    let profile = blaming(of_shaft, () => teeth.profile())
    sharp_tip_diameter = Some(2.0 * teeth.sharp_tip_radius()) catch {
      _ => None
    }
    profile
  }
  let shaft_outline = blaming(of_shaft, () => shaft.outline(tolerance))
  let hub = blaming(of_both, () => shaft.hub_for(fit))
  let hub_outline = blaming(of_both, () => hub.outline(tolerance))
  let play = blaming(of_both, () => shaft.play(hub))
  let hub_major = 2.0 * hub.outer
  let hub_minor = 2.0 * hub.inner
  (
    { shaft: shaft_outline, hub: hub_outline, },
    {
      teeth: n.teeth,
      shaft_major_diameter: major,
      shaft_minor_diameter: minor,
      hub_major_diameter: hub_major,
      hub_minor_diameter: hub_minor,
      pitch_diameter: None,
      base_diameter: None,
      form_diameter: None,
      undercut: None,
      sharp_tip_diameter,
      side_clearance_each: fit.side_clearance,
      tip_gap: (hub_major - major) / 2.0,
      root_gap: (hub_minor - minor) / 2.0,
      form_gap: None,
      turning_play: degrees(play),
      positions: n.teeth,
      master_tooth: None,
      master_turn: None,
      flank_tolerance: None,
    },
  )
}

///|
/// The module that puts the tips of a shaft's teeth at `radius`.
fn module_for(
  teeth : Double,
  addendum : Double,
  shift : Double,
  radius : Double,
) -> Double? {
  let across = teeth + 2.0 * (addendum + shift)
  if is_finite(across) && across > 0.0 {
    let modul = 2.0 * radius / across
    if is_finite(modul) && modul > 0.0 {
      return Some(modul)
    }
  }
  None
}

///|
/// Radii this close to `radius` are the same size.
pub fn same_size(radius : Double) -> Double {
  larger(1.0e-3 * radius, 1.0e-3)
}

///|
/// The numbers with the size of the teeth taken from a shaft of this radius, where none is given
/// or the one given is the same.
pub fn Numbers::fit_to_shaft(self : Numbers, radius : Double) -> Numbers {
  let addendum = self.addendum.unwrap_or(0.5)
  let shift = self.profile_shift.unwrap_or(0.0)
  let teeth = self.teeth.to_double()
  let asked = match self.kind {
    Involute => self.modul.map(m => m * (teeth / 2.0 + addendum + shift))
    _ => self.major_diameter.map(d => d / 2.0)
  }
  if asked is Some(major) && !((major - radius).abs() <= same_size(radius)) {
    return self
  }
  match self.kind {
    Involute => { ..self, modul: module_for(teeth, addendum, shift, radius), }
    _ => { ..self, major_diameter: Some(2.0 * radius), }
  }
}

///|
/// How far a cutter reaches past the teeth.
pub fn tool_margin(depth : Double) -> Double {
  larger(0.1 * larger(depth, 0.0), 1.0e-3)
}

///|
/// The radius of a cutter that reaches from the roots past `out_to`.
pub fn cutter_radius(
  diameter : Double,
  root : Double,
  out_to : Double,
  margin : Double,
) -> Double raise Failure {
  if !(is_finite(diameter) && diameter <= MAX_LENGTH) {
    raise Refused(CutterNotANumber(most=MAX_LENGTH))
  }
  let least = out_to - root + margin
  if !(diameter / 2.0 > least) {
    raise Refused(CutterTooSmall(at_least=2.0 * least))
  }
  diameter / 2.0
}

///|
fn chamfer_of(
  size : Double?,
  distance2 : Double?,
  angle : Double?,
  names : (Quantity, Quantity, Quantity),
) -> Chamfer? raise Failure {
  let (chamfer, by_distance, by_angle) = names
  if size is None {
    if distance2 is Some(_) {
      raise Refused(ChamferShapeWithout(quantity=by_distance, chamfer~))
    }
    if angle is Some(_) {
      raise Refused(ChamferShapeWithout(quantity=by_angle, chamfer~))
    }
  }
  if distance2 is Some(_) && angle is Some(_) {
    raise Refused(
      ChamferBothShapes(distance2=by_distance, angle=by_angle, chamfer~),
    )
  }
  if distance2 is Some(value) &&
    !(is_finite(value) && value > 0.0 && value <= MAX_LENGTH) {
    raise Refused(
      ChamferDistanceRange(quantity=by_distance, most=MAX_LENGTH, value~),
    )
  }
  if angle is Some(value) && !(is_finite(value) && value > 0.0 && value < 90.0) {
    raise Refused(ChamferAngleRange(quantity=by_angle, value~))
  }
  guard size is Some(size) && size > 0.0 else { return None }
  let radial = match (distance2, angle) {
    (Some(across), _) => across
    (None, Some(angle)) => size * @det.tan(radians(angle))
    (None, None) => size
  }
  Some({ axial: size, radial, })
}

///|
/// The teeth for the numbers, or why there are none.
pub fn Numbers::plan(self : Numbers) -> Plan raise Failure {
  let n = self
  if !is_finite(n.length) {
    raise Refused(NotANumber(Length))
  }
  if !(n.length >= LEAST_LENGTH && n.length <= MAX_LENGTH) {
    raise Refused(
      LengthRange(least=LEAST_LENGTH, most=MAX_LENGTH, value=n.length),
    )
  }
  let makes_hub = n.make != Shaft
  if !makes_hub && n.hub_diameter is Some(_) {
    raise Refused(HubDiameterWithoutHub)
  }
  let hub_diameter = number(n.hub_diameter, HubDiameter)
  if makes_hub && hub_diameter is None {
    raise Refused(HubDiameterRequired)
  }
  if n.master is None && n.master_angle is Some(_) {
    raise Refused(MasterAngleWithoutMaster)
  }
  let master_angle = number_or(n.master_angle, MasterAngle, 0.0)
  if !(master_angle.abs() <= MOST_MASTER_ANGLE) {
    raise Refused(MasterAngleOutOfRange(master_angle))
  }
  ignore(number(n.cutter_diameter, CutterDiameter))
  for
    chamfer in [
      (n.end_chamfer, Quantity::EndChamfer),
      (n.entry_chamfer, EntryChamfer),
    ] {
    let (given, quantity) = chamfer
    if number(given, quantity) is Some(size) &&
      !(size >= 0.0 && size <= MAX_LENGTH) {
      raise Refused(ChamferRange(quantity~, most=MAX_LENGTH, value=size))
    }
  }
  let end_chamfer = chamfer_of(
    n.end_chamfer,
    n.end_chamfer_distance2,
    n.end_chamfer_angle,
    (EndChamfer, EndChamferDistance2, EndChamferAngle),
  )
  let entry_chamfer = chamfer_of(
    n.entry_chamfer,
    n.entry_chamfer_distance2,
    n.entry_chamfer_angle,
    (EntryChamfer, EntryChamferDistance2, EntryChamferAngle),
  )
  let (pair, made) = if n.kind == Involute {
    involute_teeth(n)
  } else {
    straight_teeth(n)
  }
  if n.cutter_diameter is Some(diameter) {
    let (root, top) = pair.shaft.radii
    let margin = tool_margin(top - root)
    ignore(cutter_radius(diameter, root, top + margin, margin))
  }
  if makes_hub && hub_diameter is Some(od) {
    let hub_major = made.hub_major_diameter / 2.0
    let shaft_minor = made.shaft_minor_diameter / 2.0
    let least = hub_major + LEAST_RIM * larger(hub_major - shaft_minor, 0.0)
    if od > MAX_LENGTH {
      raise Refused(HubDiameterTooLarge(most=MAX_LENGTH, value=od))
    }
    if !(od / 2.0 > least) {
      raise Refused(
        NoRim(at_least=(2.0 * least * 100.0 - 1.0e-6).ceil() / 100.0),
      )
    }
  }
  let master = match n.master {
    None => None
    Some(form) =>
      Some(
        pair.with_master_spline(form, master_angle) catch {
          Invalid(NoCornerOnSmallest) => raise Refused(MasterToothOut)
          Invalid(NoCornerOnLargest) => raise Refused(MasterWideTooth)
          e => raise blamed([{ numbers: [("teeth", Teeth)], reasons: [], }], e)
        },
      )
  }
  let teeth = @cmp.maximum(n.teeth, 1)
  let tooth_pitch = TAU / teeth.to_double()
  let (pair, made, turn, skip) = match master {
    None => (pair, made, 0.0, -1)
    Some(keyed) => {
      let { tooth, turn, .. } = keyed.placement
      let made = {
        ..made,
        positions: 1,
        master_tooth: Some(tooth),
        master_turn: Some(degrees(turn)),
      }
      (keyed.pair, made, turn, tooth)
    }
  }
  let tooth_at = if master is Some(_) {
    turn + tooth_pitch * ((skip + teeth / 2) % teeth).to_double()
  } else {
    0.0
  }
  let spaced_teeth : Array[SpacedTooth] = []
  for k in 0..<teeth {
    if k != skip {
      spaced_teeth.push({ tooth: k, angle: turn + tooth_pitch * k.to_double(), })
    }
  }
  let first = match spaced_teeth.get(0) {
    Some(s) => s.tooth.to_double()
    None => 0.0
  }
  {
    pair,
    made,
    master,
    tooth_pitch,
    tooth_at,
    end_chamfer,
    entry_chamfer,
    shaft_seam: turn + tooth_pitch * (first + 0.5),
    hub_seam: turn + tooth_pitch * first,
    spaced_teeth,
  }
}
