// What the builder tells of a weld it built.

///|
#derive(Eq, Debug)
pub(all) enum Notice {
  /// The size asked is too large for the joint: built at this share of it.
  SizeReduced(Double)
  /// So many picks name no inside corner.
  PicksSkipped(Int32)
  /// The legs are longer than the thinner part is thick.
  LargerThanParts(legs~ : Double, thinner~ : Double)
  /// A concave face takes the throat under what the legs give.
  ConcavityPastStandard(
    joint~ : Int32,
    throat~ : Double,
    size~ : Double,
    source~ : String,
  )
  /// A hole lies under a toe, clear of the joint.
  HoleUnderToe(joint~ : Int32, part~ : String)
  /// The other side has no bead, and why.
  OtherSideNotBuilt(String)
  /// So many joints are gone with their parts, the first for this reason.
  JointsLost(count~ : Int32, why~ : String)
  /// Another part of the body stands behind the point picked: the other side's bead lies behind
  /// that, not along the wall's own back.
  BehindMore(joint~ : Int32, through~ : Double, thick~ : Double)
  /// How long the weld is.
  PathLength(Double)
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
    LargerThanParts(legs~, thinner~) =>
      Some(
        "Legs of \{fixed(legs, 2)} mm are longer than the thinner part is thick (\{fixed(thinner, 2)} mm): no fillet needs to be larger than that (AWS D1.1:2025 Table 7.7 note b). Built as asked.",
      )
    OtherSideNotBuilt(why) =>
      Some(
        "The other side's weld cannot be built on these parts (\{why}): only the arrow side is drawn. The symbol keeps both sides.",
      )
    BehindMore(joint~, through~, thick~) =>
      Some(
        "joint \{joint}: something stands behind the point picked, so the other side's bead lies \{fixed(through, 2)} mm behind it and not along the wall's own back (\{fixed(thick, 2)} mm): pick the joint where nothing stands behind it",
      )
    JointsLost(count~, why~) =>
      Some(
        "\{count} of the weld's joints are gone and were left out (\{why}): the rest is built. They come back with their part.",
      )
    ConcavityPastStandard(..) | HoleUnderToe(..) | PathLength(_) => None
  }
}

///|
/// The notice in the words of the welds' status: `text`, and those it leaves out.
pub fn Notice::said(self : Notice) -> String? {
  match self {
    ConcavityPastStandard(joint~, throat~, size~, source~) =>
      Some(
        "joint \{joint}: the concave face takes the throat to \{fixed(throat, 2)} mm, under the \{fixed(size, 2)} mm throat its legs give: a throat short along the whole weld is a long imperfection, not permitted by \{source}",
      )
    HoleUnderToe(joint~, part~) =>
      Some(
        "a hole lies under a toe of joint \{joint}'s bead in \{part}, without crossing the joint: the bead is built over it",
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
    _ => None
  }
}

///|
fn fixed(x : Double, places : Int32) -> String {
  @dxf.fixed(x, places)
}
