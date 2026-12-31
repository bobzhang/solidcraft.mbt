// What a splined shaft and hub can be refused for, in the words of the original
// (`crates/feature-shaft-spline/src/teeth_error.rs`).

///|
/// A reason that names no number.
#derive(Eq, Debug)
pub(all) enum Why {
  NotASpline
  SourceTooCoarse
  ToleranceTooFineForSize
  SplineNotWithin
  FittedNotFinite
  CurveHasNoLength
  FitNotSolvable
  SystemNotSquare
  TooManyControlPoints
  CurvePointCount
  FilletMissesFlank
  ToothThickness
  RootAboveTipRound
  RootInsideAxis
  TipRoundsOverlap
  CutThrough
  FilletsCross
  NoFlankLeft
  PointedBelowTip
  SpacesAsWideAsPitch
  TipsBelowBase
  RootsInsideRound
  SpacesMeetAtTips
  RootRoundsOverlap
  HubReachesFillet
  HubRoundsReachTips
  AngleNotANumber
  NoCornerOnSmallest
  NoCornerOnLargest
  MasterAngleRange
  CurveTooFine
  CrossingCheckTooIntricate
  OutlineNotFinite
  PiecesDoNotJoin
  OutlineTooFine
  TooCoarse
  NotCounterClockwise
  CrossesItself
  NoTopNearAngle
  TopsMeet
  ToothAngleNotANumber
  TurnsFreely
  FlankMissesCircles
  ChamferTooLarge
  MajorRoundTooLarge
  MinorRoundTooLarge
  TipCornersMeet
  TeethMeetAtRoot
  HubRootRoundsMeet
  HubTeethTooNarrow
  NoStraightFlank
  HubRootRoundsTooClose
  HubTipsTooClose
  MinorNotSmaller
  MinorClearanceTooLarge
  FlanksParallel
  FlanksNearlyParallel
}

///|
pub fn Why::words(self : Why) -> String {
  match self {
    NotASpline => "the knots and control points do not describe a spline"
    SourceTooCoarse =>
      "the outline must be made at a fortieth of the tolerance asked of the splines, or finer"
    ToleranceTooFineForSize =>
      "the tolerance is too fine for numbers of the outline's size"
    SplineNotWithin => "a spline could not be brought within the tolerance"
    FittedNotFinite => "the fitted spline would not be finite"
    CurveHasNoLength => "a curve of the outline has no length"
    FitNotSolvable =>
      "the points do not fix the curve: the fit cannot be solved"
    SystemNotSquare => "the system is not square or its sides do not agree"
    TooManyControlPoints =>
      "a curve would need more control points than allowed to keep the tolerance"
    CurvePointCount => "a curve of the outline has too few or too many points"
    FilletMissesFlank => "the root fillet and the flank would not meet"
    ToothThickness =>
      "the tooth would be thinner than nothing or as wide as the pitch"
    RootAboveTipRound =>
      "the root must lie below the pitch circle by more than the tool's tip radius"
    RootInsideAxis => "the root circle would be inside the axis"
    TipRoundsOverlap =>
      "the tool's tip radius is too large: its two rounds would overlap"
    CutThrough =>
      "the undercut would cut the tooth through at its root: its two root fillets would meet"
    FilletsCross => "the root fillets of neighbouring teeth would cross"
    NoFlankLeft =>
      "the tip circle is at or below the start of the flank: no flank is left"
    PointedBelowTip => "the teeth would come to a point below the tip circle"
    SpacesAsWideAsPitch =>
      "the spaces would be as wide as the pitch: no tooth is left"
    TipsBelowBase => "the tips of the teeth would be below the base circle"
    RootsInsideRound =>
      "the roots must lie outside the tips by more than the fillet radius"
    SpacesMeetAtTips => "the spaces would meet at the tips: no tooth is left"
    RootRoundsOverlap => "the root rounds are too large: they would overlap"
    HubReachesFillet =>
      "the hub's teeth would reach into the shaft's root fillet"
    HubRoundsReachTips =>
      "the hub's root rounds would reach the shaft's tip corners: the rounds are too large for the tip clearance"
    AngleNotANumber => "the angle is not a number"
    NoCornerOnSmallest =>
      "no corner of the teeth lies on the smallest circle: no tooth or space can be closed there"
    NoCornerOnLargest =>
      "no corner of the teeth lies on the largest circle: the tops of the teeth and the bottoms of the spaces need a flat part to join"
    MasterAngleRange =>
      "the angle of the master spline must be from -360 to 360 degrees"
    CurveTooFine =>
      "the tolerance is too fine: a curve would need too many points"
    CrossingCheckTooIntricate =>
      "the outline is too intricate to check that it does not cross itself"
    OutlineNotFinite => "the outline would not be finite"
    PiecesDoNotJoin =>
      "the pieces of the tooth would not join into a closed outline"
    OutlineTooFine =>
      "the tolerance is too fine: the outline would need too many points"
    TooCoarse =>
      "the tolerance is too coarse: the outline would have fewer than three points"
    NotCounterClockwise =>
      "the outline must run counter-clockwise around an area"
    CrossesItself => "the outline would cross itself"
    NoTopNearAngle => "no top of a tooth lies near the angle asked for"
    TopsMeet => "the tops of two teeth meet: there is no space between them"
    ToothAngleNotANumber => "the angle of the tooth is not a number"
    TurnsFreely =>
      "the parts can turn freely: nothing stops the one on the other"
    FlankMissesCircles =>
      "the flank does not cross both circles: the teeth are too wide"
    ChamferTooLarge => "the chamfer is too large for the tooth"
    MajorRoundTooLarge =>
      "the round at the major circle is too large for the tooth"
    MinorRoundTooLarge =>
      "the round at the minor circle is too large for the tooth"
    TipCornersMeet =>
      "the corners of a tooth would meet: no tip is left on the major circle"
    TeethMeetAtRoot =>
      "neighbouring teeth would meet at the root: no space is left between them"
    HubRootRoundsMeet =>
      "the hub's root rounds would meet: no root is left at the bottom of the space"
    HubTeethTooNarrow =>
      "the hub's teeth would be too narrow: neighbouring spaces would meet"
    NoStraightFlank => "the corners leave no straight flank between them"
    HubRootRoundsTooClose =>
      "the hub's root rounds would come closer to the shaft's tips than the smallest clearance"
    HubTipsTooClose =>
      "the tips of the hub's teeth would come closer to the shaft's root rounds than the smallest clearance"
    MinorNotSmaller =>
      "the minor diameter must be smaller than the major diameter"
    MinorClearanceTooLarge =>
      "the minor clearance would take the hub's teeth out beyond the shaft's tips: nothing would drive"
    FlanksParallel => "the flanks are parallel: they do not meet"
    FlanksNearlyParallel =>
      "the flanks are so nearly parallel that they meet too far away to say"
  }
}

///|
/// A number of the request.
#derive(Eq, Debug)
pub(all) enum Quantity {
  Teeth
  Length
  Module
  PressureAngle
  Addendum
  Dedendum
  RootFillet
  ProfileShift
  Thinning
  HubAddendum
  TipClearance
  FormClearance
  MajorDiameter
  MinorDiameter
  ToothWidth
  FlankAngle
  RootRound
  TipSize
  MajorClearance
  MinorClearance
  HubTipRound
  SideClearance
  HubRootRound
  HubDiameter
  MasterSpline
  MasterAngle
  CutterDiameter
  EndChamfer
  EntryChamfer
  EndChamferDistance2
  EndChamferAngle
  EntryChamferDistance2
  EntryChamferAngle
}

///|
/// The name a request has for it.
pub fn Quantity::key(self : Quantity) -> String {
  match self {
    Teeth => "teeth"
    Length => "length"
    Module => "module"
    PressureAngle => "pressure_angle"
    Addendum => "addendum"
    Dedendum => "dedendum"
    RootFillet => "root_fillet"
    ProfileShift => "profile_shift"
    Thinning => "thinning"
    HubAddendum => "hub_addendum"
    TipClearance => "tip_clearance"
    FormClearance => "form_clearance"
    MajorDiameter => "major_diameter"
    MinorDiameter => "minor_diameter"
    ToothWidth => "tooth_width"
    FlankAngle => "flank_angle"
    RootRound => "root_round"
    TipSize => "tip_size"
    MajorClearance => "major_clearance"
    MinorClearance => "minor_clearance"
    HubTipRound => "hub_tip_round"
    SideClearance => "side_clearance"
    HubRootRound => "hub_root_round"
    HubDiameter => "hub_diameter"
    MasterSpline => "master_spline"
    MasterAngle => "master_angle"
    CutterDiameter => "cutter_diameter"
    EndChamfer => "end_chamfer"
    EntryChamfer => "entry_chamfer"
    EndChamferDistance2 => "end_chamfer_distance2"
    EndChamferAngle => "end_chamfer_angle"
    EntryChamferDistance2 => "entry_chamfer_distance2"
    EntryChamferAngle => "entry_chamfer_angle"
  }
}

///|
fn Quantity::named(self : Quantity) -> String {
  "`\{self.key()}`"
}
