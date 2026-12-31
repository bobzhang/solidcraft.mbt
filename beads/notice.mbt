// What the builder tells of a weld it built.

///|
#derive(Eq, Debug)
pub(all) enum Notice {
  /// The size asked is too large for the joint: built at this share of it.
  SizeReduced(Double)
  /// So many picks name no inside corner.
  PicksSkipped(Int32)
  /// Two picked faces meet in a corner of their own, which gets no bead.
  CornersLeft(Int32)
  /// Two picked faces meet in a corner the original doesn't always find.
  CornersFound(Int32)
  /// The legs are longer than the thinner part is thick.
  LargerThanParts(legs~ : Double, thinner~ : Double)
  /// A concave face takes the throat under what the legs give.
  ConcavityPastStandard(
    joint~ : Int32,
    throat~ : Double,
    size~ : Double,
    source~ : String,
  )
  /// The bead stops where a part ends before the edge it lies along does.
  StopsAtPartEnd(joint~ : Int32, length~ : Double, edge_length~ : Double)
  /// The bead stops at a gap in its joint, and goes on past it.
  StopsAtGap(joint~ : Int32, stretches~ : Int32, length~ : Double)
  /// The faces meet at an angle outside the band a standard gives, on a T or on any joint.
  AngleOutside(
    joint~ : Int32,
    degrees~ : Double,
    band~ : (Double, Double),
    source~ : String,
    tee~ : Bool,
  )
  /// A convex face stands out more than a standard allows.
  ConvexityPastStandard(
    joint~ : Int32,
    height~ : Double,
    limit~ : Double,
    source~ : String,
  )
  /// The throat is under the least a standard gives.
  ThroatUnderMinimum(
    joint~ : Int32,
    throat~ : Double,
    minimum~ : Double,
    source~ : String,
  )
  /// The smaller leg is under the least a standard gives for the thicker part.
  LegUnderMinimum(
    joint~ : Int32,
    leg~ : Double,
    minimum~ : Double,
    thickness~ : Double,
    source~ : String,
  )
  /// A leg along a plate's edge is longer than a standard allows.
  LegPastEdge(
    joint~ : Int32,
    leg~ : Double,
    limit~ : Double,
    thickness~ : Double,
    source~ : String,
  )
  /// The convex face is drawn lower than asked, as high as it fits.
  FaceHeightReduced(asked~ : Double, height~ : Double)
  /// So many joints are too narrow for the size and have no bead; the longest leg that fits one.
  JointsTooNarrow(count~ : Int32, fits~ : Double?)
  /// A hole lies under a toe, clear of the joint.
  HoleUnderToe(joint~ : Int32, part~ : String)
  /// The other side has no bead, and why.
  OtherSideNotBuilt(String)
  /// One bead doesn't go round the foot, for this reason.
  AroundNotBuilt(String)
  /// The foot's ends are flush with the part it stands on.
  AroundEndsFlush
  /// So many joints are gone with their parts, the first for this reason.
  JointsLost(count~ : Int32, why~ : String)
  /// Another part of the body stands behind the point picked: the other side's bead lies behind
  /// that, not along the wall's own back.
  BehindMore(joint~ : Int32, through~ : Double, thick~ : Double)
  /// The parts stand apart, past what a standard lets pass: both legs grew by the gap.
  Gap(
    least~ : Double,
    most~ : Double,
    band~ : Double,
    source~ : String,
    asked~ : Double,
    legs~ : Double,
  )
  /// One part reaches so far into the other.
  Overlap(Double)
  /// A part is cut away under the bead over some of the joint: the bead is on the rest.
  CutAway(cut~ : Double, kept~ : Double)
  /// The legs run past the edge of a face, up the joint or along it: built as long as fits.
  LegCapped(part~ : String, rising~ : Bool, asked~ : Double, legs~ : Double)
  /// How long the weld is.
  PathLength(Double)
  /// An outside corner two beads meet at, `corners` how they do, `swaps` whether a mitre fits.
  Corner(at~ : Vec3, corners~ : String, swaps~ : Bool)
  /// Taller than one pass lays, by a standard's table: laid in passes without being asked.
  PassesByThemselves(passes~ : UInt32, limit~ : Double, table~ : String)
  /// The passes in each layer, from the root out.
  PassLayout(Array[UInt32])
  /// Passes are asked for, or a standard asks for them, and the weld is drawn whole.
  PassesNotShown
  /// What a groove's fill or its plates have to tell, in words.
  Groove(String, warning~ : Bool)
  /// What the beads of a curved joint have to tell, in words.
  Curved(String)
  /// A bead along a curved joint, whose shape no comparison with the original vouches for yet.
  NotCompared
  /// A spot's sheet apart from the one before it, pressed into it, or leaning.
  FitUp(part~ : String, what~ : String)
  /// A spot that goes through other sheets than the first one does.
  StackDiffers(
    spot~ : Int32,
    sheets~ : Array[String],
    first_spot~ : Int32,
    first~ : Array[String],
  )
  /// A row of spots closer than ISO 14373 recommends: by which rule, the distance, and what passes.
  SpotRow(rule~ : String, value~ : Double, passes~ : Double)
  /// So many spots found no sheet under them.
  SpotJoinsNothing(Int32)
  /// A tack, counted from 0, runs past the joint's end and is cut there to a length.
  TackCut(tack~ : Int32, length~ : Double)
  /// A tack overlaps another one.
  TackOverlap(Int32)
  /// A tack's point lay off the joint and was moved onto it.
  TackMoved(tack~ : Int32, by~ : Double)
  /// The parts stand apart at a tack, which bridges the gap.
  TackGap(tack~ : Int32, gap~ : Double)
  /// A stud leans so many degrees off square to its face.
  StudTilted(Double)
  /// The edges of a surfacing layer stay square, for this reason.
  EdgesSquare(String)
  /// How far under the hole of a plug weld the part below lies.
  PlugGap(Double)
  /// A stud's foot stands so far off its face.
  StudGap(Double)
  /// A stud's foot lies so far in its face.
  StudSunk(Double)
  /// A root bead drawn lower than asked, so high, or not at all.
  RootBead(Double?)
}

///|
/// The notice in the words shown beside the weld; `None` for one that has none.
pub fn Notice::text(self : Notice) -> String? {
  match self {
    SizeReduced(share) =>
      Some(
        "The size is too large for this joint: the weld is drawn at \{fixed(share * 100.0, 0)} % of it, the largest that fits.",
      )
    PicksSkipped(count) =>
      Some("\{count} of the picks name no inside corner and were left out.")
    CornersLeft(count) =>
      Some(
        "\{count} of the corners between two picked faces got no bead: pick the edge there too if it should have one.",
      )
    CornersFound(count) =>
      Some(
        "\{count} of the corners between two picked faces got a bead that SolidCraft may leave out: pick the edge there to have it in both.",
      )
    LargerThanParts(legs~, thinner~) =>
      Some(
        "Legs of \{fixed(legs, 2)} mm are longer than the thinner part is thick (\{fixed(thinner, 2)} mm): no fillet needs to be larger than that (AWS D1.1:2025 Table 7.7 note b). Built as asked.",
      )
    PassesNotShown =>
      Some(
        "Passes are shown on straight grooves, straight fillets and fillet rings only for now: this weld is drawn whole.",
      )
    PassesByThemselves(passes~, limit~, table~) =>
      Some(
        "One pass lays at most \{fixed(limit, 0)} mm here (\{table}): the weld is laid in \{passes} passes. Set the passes under Multiple passes.",
      )
    OtherSideNotBuilt(why) =>
      Some(
        "The other side's weld cannot be built on these parts (\{why}): only the arrow side is drawn. The symbol keeps both sides.",
      )
    AroundNotBuilt(why) =>
      Some(
        "The weld cannot be built all around this part's foot (\{why}): the bead is drawn only on the sides where it builds.",
      )
    AroundEndsFlush =>
      Some(
        "All around: the foot's ends are flush with the part it stands on, so nothing is welded round them; a bead lies along each side.",
      )
    BehindMore(joint~, through~, thick~) =>
      Some(
        "joint \{joint}: something stands behind the point picked, so the other side's bead lies \{fixed(through, 2)} mm behind it and not along the wall's own back (\{fixed(thick, 2)} mm): pick the joint where nothing stands behind it",
      )
    JointsLost(count~, why~) =>
      Some(
        "\{count} of the weld's joints are gone and were left out (\{why}): the rest is built. They come back with their part.",
      )
    FaceHeightReduced(asked~, height~) =>
      Some(
        "A convex face \{fixed(asked, 2)} mm high does not fit on this narrow fillet: it is drawn \{fixed(height, 2)} mm high, the most that fits.",
      )
    JointsTooNarrow(count~, fits~) => {
      let left = "\{count} of the joints are too narrow for this size and were left out"
      Some(
        match fits {
          Some(leg) =>
            "\{left}: the largest leg that fits there is \{fixed(leg, 2)} mm."
          None => "\{left}."
        },
      )
    }
    Gap(least~, most~, band~, source~, asked~, legs~) =>
      Some(
        "The parts stand \{fixed(least, 2)} to \{fixed(most, 2)} mm apart along the joint, past \{fixed(band, 2)} mm (\{source}): both legs grow by the gap, from \{fixed(asked, 2)} to \{fixed(legs, 2)} mm.",
      )
    Overlap(by) =>
      Some(
        "One part reaches \{fixed(by, 2)} mm into the other: the fillet is built on the outer faces.",
      )
    CutAway(cut~, kept~) =>
      Some(
        "A part is cut away under the bead (a notch or a cut-out) over \{fixed(cut, 1)} mm of the joint: the fillet is built on the rest, \{fixed(kept, 1)} mm.",
      )
    LegCapped(part~, rising~, asked~, legs~) => {
      let face = if rising {
        "the face rising from the joint"
      } else {
        "the face along the joint"
      }
      Some(
        "Legs of \{fixed(asked, 2)} mm run past the edge of \{part} (\{face}): the fillet is built with legs of \{fixed(legs, 2)} mm, \{fixed(asked - legs, 2)} mm short, the largest a fillet along that edge takes (AWS D1.1:2025 4.5.2.9).",
      )
    }
    TackCut(tack~, length~) =>
      Some(
        "Tack \{tack + 1} runs past the end of the joint: cut there, \{fixed(length, 1)} mm long.",
      )
    TackOverlap(tack) => Some("Tack \{tack + 1} overlaps another tack.")
    TackMoved(tack~, by~) =>
      Some(
        "Tack \{tack + 1}'s point lay \{fixed(by, 2)} mm off the joint: moved onto it.",
      )
    TackGap(tack~, gap~) =>
      Some(
        "At tack \{tack + 1} the parts stand \{fixed(gap, 2)} mm apart: the tack bridges the gap.",
      )
    StudTilted(degrees) =>
      Some(
        "The stud leans \{fixed(degrees, 1)}° off square to the face: the collar is built round its axis.",
      )
    PlugGap(gap) =>
      Some(
        "The part below lies \{fixed(gap, 2)} mm under the hole: the gap is not filled.",
      )
    StudGap(by) =>
      Some(
        "The stud's foot stands \{fixed(by, 2)} mm off the face: the collar bridges the gap.",
      )
    StudSunk(by) =>
      Some(
        "The stud's foot is sunk \{fixed(by, 2)} mm into the face: the collar is built on the face.",
      )
    Groove(text, ..) => Some("\{capital(text)}.")
    Curved(text) => Some(text)
    NotCompared =>
      Some(
        "This bead on a curved joint hasn't been compared with SolidCraft yet.",
      )
    SpotJoinsNothing(count) =>
      Some(
        "\{count} spot(s) find no sheet under them within \{fixed(STACK_REACH, 0)} mm: each is drawn as its mark on this sheet only and joins nothing. Bring the sheets together, or pick a face of the sheet below too.",
      )
    RootBead(Some(height)) =>
      Some(
        "The root opening is too narrow for the root bead asked for: it is drawn \{fixed(height, 1)} mm high.",
      )
    RootBead(None) =>
      Some(
        "No root bead is drawn: the joint is closed at the root, or too narrow there for one. Open the gap between the plates.",
      )
    ConcavityPastStandard(..)
    | HoleUnderToe(..)
    | StopsAtPartEnd(..)
    | StopsAtGap(..)
    | AngleOutside(..)
    | ConvexityPastStandard(..)
    | ThroatUnderMinimum(..)
    | LegUnderMinimum(..)
    | LegPastEdge(..)
    | PathLength(_)
    | FitUp(..)
    | StackDiffers(..)
    | SpotRow(..)
    | Corner(..)
    | PassLayout(_)
    | EdgesSquare(_) => None
  }
}

///|
/// The notice in the words of the welds' status: `text`, and those it leaves out.
pub fn Notice::said(self : Notice) -> String? {
  match self {
    PassesNotShown =>
      Some("the weld's passes are drawn on straight grooves only for now")
    ConcavityPastStandard(joint~, throat~, size~, source~) =>
      Some(
        "joint \{joint}: the concave face takes the throat to \{fixed(throat, 2)} mm, under the \{fixed(size, 2)} mm throat its legs give: a throat short along the whole weld is a long imperfection, not permitted by \{source}",
      )
    HoleUnderToe(joint~, part~) =>
      Some(
        "a hole lies under a toe of joint \{joint}'s bead in \{part}, without crossing the joint: the bead is built over it",
      )
    StopsAtPartEnd(joint~, length~, edge_length~) =>
      Some(
        "on joint \{joint} an edge runs past the end of the part it lies on: the bead stops where that part ends, \{fixed(length, 2)} mm of the edge's \{fixed(edge_length, 2)} mm",
      )
    StopsAtGap(joint~, stretches~, length~) =>
      Some(
        "the bead on joint \{joint} stops at a gap in the joint (a hole, cope or notch): built in \{stretches} stretches, \{fixed(length, 2)} mm in all",
      )
    AngleOutside(joint~, degrees~, band~, source~, tee~) => {
      let gives = if tee {
        "recommends for a T welded from one side: advice on the preparation, not a strength problem"
      } else {
        "gives for a fillet weld: the bead builds on the real faces all the same"
      }
      Some(
        "the faces of joint \{joint} meet at \{fixed(degrees, 1)}°, outside the \{fixed(band.0, 0)} to \{fixed(band.1, 0)}° \{source} \{gives}",
      )
    }
    ConvexityPastStandard(joint~, height~, limit~, source~) =>
      Some(
        "joint \{joint}: the convex face's height \{fixed(height, 2)} mm passes \{source}'s limit of \{fixed(limit, 2)} mm for this weld's face width",
      )
    ThroatUnderMinimum(joint~, throat~, minimum~, source~) =>
      Some(
        "joint \{joint}'s effective throat \{fixed(throat, 2)} mm is under the \{fixed(minimum, 2)} mm \{source} gives for a fillet weld: the weld builds all the same",
      )
    LegUnderMinimum(joint~, leg~, minimum~, thickness~, source~) =>
      Some(
        "joint \{joint}'s smaller leg \{fixed(leg, 2)} mm is under the \{fixed(minimum, 2)} mm \{source} gives for its thicker part (\{fixed(thickness, 2)} mm): the weld builds all the same",
      )
    LegPastEdge(joint~, leg~, limit~, thickness~, source~) =>
      Some(
        "on joint \{joint} the leg \{fixed(leg, 2)} mm runs up the edge of a plate \{fixed(thickness, 2)} mm thick and passes \{source}'s limit of \{fixed(limit, 2)} mm: the toe reaches the plate's corner, where the edge melts away",
      )
    Gap(most~, band~, source~, asked~, legs~, ..) =>
      Some(
        "the parts stand up to \{fixed(most, 2)} mm apart, past the \{fixed(band, 2)} mm \{source} allows: the legs grow from \{fixed(asked, 2)} to \{fixed(legs, 2)} mm",
      )
    Overlap(by) =>
      Some(
        "one part reaches \{fixed(by, 2)} mm into the other: welded on the outer faces",
      )
    CutAway(cut~, kept~) =>
      Some(
        "a part is cut away under the bead over \{fixed(cut, 1)} mm of the joint: built on the rest, \{fixed(kept, 1)} mm",
      )
    TackCut(tack~, length~) =>
      Some(
        "tack \{tack} ran past an end of the joint and was cut there to \{fixed(length, 2)} mm",
      )
    TackOverlap(tack) => Some("tack \{tack} overlaps another tack")
    TackMoved(tack~, by~) =>
      Some(
        "tack \{tack}'s point lay \{fixed(by, 2)} mm off the joint and was moved onto it",
      )
    TackGap(tack~, gap~) =>
      Some(
        "at tack \{tack} the parts stand \{fixed(gap, 2)} mm apart: the tack bridges it",
      )
    StudTilted(degrees) =>
      Some(
        "the stud's axis leans \{fixed(degrees, 1)}° off the face's normal: the collar is built round the stud's axis",
      )
    EdgesSquare(why) =>
      Some(
        "the edges asked for were refused by the kernel (\{why}): they stay square",
      )
    PlugGap(gap) =>
      Some(
        "the part below the plug weld lies \{fixed(gap, 2)} mm under the hole: the gap is not filled",
      )
    StudGap(by) =>
      Some(
        "the stud's foot stands \{fixed(by, 2)} mm above the face: the collar bridges the gap",
      )
    StudSunk(by) =>
      Some(
        "the stud's foot lies \{fixed(by, 2)} mm into the face: the collar is built round the stud's axis",
      )
    Groove(text, ..) => Some(text)
    FitUp(part~, what~) => Some("\{part}: \{what}")
    StackDiffers(spot~, sheets~, first_spot~, first~) =>
      Some(
        "spot \{spot} goes through \{sheets.length()} sheets (\{sheets.join(", ")}), spot \{first_spot} through \{first.length()} (\{first.join(", ")})",
      )
    notice => notice.text()
  }
}

///|
/// A notice as the list of welds tells it: its code, the numbers and the words it takes.
pub(all) struct Told {
  code : String
  values : Array[(String, Double)]
  words : Array[(String, String)]
}

///|
pub fn Notice::told(self : Notice) -> Told? {
  match self {
    ConcavityPastStandard(joint~, throat~, size~, source~) =>
      Some({
        code: "concavity_past_standard",
        values: [
          ("joint", joint.to_double()),
          ("throat", throat),
          ("size", size),
        ],
        words: [("source", source)],
      })
    StopsAtGap(joint~, stretches~, length~) =>
      Some({
        code: "stops_at_gap",
        values: [
          ("joint", joint.to_double()),
          ("stretches", stretches.to_double()),
          ("length", length),
        ],
        words: [],
      })
    AngleOutside(joint~, degrees~, band~, source~, tee~) =>
      Some({
        code: if tee {
          "angle_outside_preparation"
        } else {
          "angle_outside_standard"
        },
        values: [
          ("joint", joint.to_double()),
          ("degrees", degrees),
          ("least", band.0),
          ("most", band.1),
        ],
        words: [("source", source)],
      })
    HoleUnderToe(joint~, part~) =>
      Some({
        code: "hole_under_toe",
        values: [("joint", joint.to_double())],
        words: [("part", part)],
      })
    JointsLost(count~, why~) =>
      Some({
        code: "joints_lost",
        values: [("count", count.to_double())],
        words: [("why", why)],
      })
    StackDiffers(spot~, sheets~, first_spot~, first~) =>
      Some({
        code: "stack_differs",
        values: [
          ("spot", spot.to_double()),
          ("count", sheets.length().to_double()),
          ("first_spot", first_spot.to_double()),
          ("first_count", first.length().to_double()),
        ],
        words: [("sheets", sheets.join(", ")), ("first", first.join(", "))],
      })
    SpotRow(rule~, value~, passes~) =>
      Some({
        code: rule,
        values: [("value", value), ("passes", passes)],
        words: [("source", "ISO 14373, clauses 7 and 11")],
      })
    AroundEndsFlush =>
      Some({ code: "around_ends_flush", values: [], words: [], })
    _ => None
  }
}

///|
fn fixed(x : Double, places : Int32) -> String {
  @dxf.fixed(x, places)
}

///|
fn capital(text : String) -> String {
  match text {
    [first, .. rest] => "\{first.to_ascii_uppercase()}\{rest}"
    _ => text
  }
}
