///|
/// How far a model may be off before a weld says so, by the kind of joint and of deviation. The
/// values are those of ISO 5817:2023, ISO 10042:2018, ISO 13920 and ISO 13919-1 for ISO 2553
/// documents and of AWS D1.1:2025 for AWS A2.4 documents, or proposed where none gives one.
/// Lengths are millimetres, tilts degrees.
#derive(Eq)
pub(all) enum Family {
  Iso
  /// An ISO 2553 document's weld whose quality names ISO 10042 (arc-welded aluminium).
  IsoAluminium
  Aws
}

///|
/// The family of a weld: its document's, or ISO 10042's where an ISO document's weld names it.
pub fn Family::of(symbol_standard : String, quality : String?) -> Family {
  if symbol_standard.has_prefix("aws") {
    Aws
  } else if quality is Some(q) && q.has_prefix("ISO 10042-") {
    IsoAluminium
  } else {
    Iso
  }
}

///|
/// A quality level.
#derive(Eq)
pub(all) enum Level {
  B
  C
  D
}

///|
/// The kinds of joint the values differ by; a tack takes its joint's own.
#derive(Eq)
pub(all) enum Joint {
  Fillet
  Butt
  Edge
  Plug
  /// Resistance spot, seam and projection welds.
  Resistance
  /// A laser or electron beam spot or seam on lapped sheets.
  Fusion
  /// Laser through a skin into a web.
  Stake
  Stud
  Surfacing
}

///|
/// What is off.
#derive(Eq)
pub(all) enum Deviation {
  /// The parts apart where they should touch.
  Gap
  /// One part reaching into the other.
  Overlap
  /// Faces that should be square or parallel.
  Tilt
  /// The joint's section changing along the weld.
  Drift
  /// A leg, cap, footprint or collar past its face's edge.
  Toe
  /// A butt's high-low, or a stake line off the web's middle.
  Misalignment
  /// A convex face's height over the line between its toes.
  Convexity
  /// The throat a concave face takes below the weld's size.
  Concavity
}

///|
/// The key a user's own value is saved under.
pub fn Deviation::key(self : Deviation) -> String {
  match self {
    Gap => "gap"
    Overlap => "overlap"
    Tilt => "tilt"
    Drift => "drift"
    Toe => "toe"
    Misalignment => "misalignment"
    Convexity => "convexity"
    Concavity => "concavity"
  }
}

///|
/// The sizes a value is read from.
pub(all) struct Sizes {
  /// The thinner part's thickness (fusion: the top sheet; stake: the skin).
  t : Double
  /// A fillet's throat; from its leg, `reach`, when not given.
  a : Double?
  /// The weld's own size across a gap: a fillet's leg, an edge cap's height, a fusion zone's
  /// depth, a stud collar's or a projection's height.
  reach : Double?
  /// The shorter leg of an angle; 400 mm or less when not given.
  l : Double?
  /// A joint round tubes.
  tube : Bool
  /// A fillet's face width between its toes.
  b : Double?
}

///|
pub fn Sizes::new(
  t : Double,
  a? : Double,
  reach? : Double,
  l? : Double,
  tube~ : Bool = false,
  b? : Double,
) -> Sizes {
  { t, a, reach, l, tube, b, }
}

///|
/// How far a deviation may go.
#derive(Eq)
pub(all) struct Band {
  /// Up to this the weld counts as perfect.
  silent : Double
  /// Past this a notice adds "outside" the standard `source` names.
  outside : Double?
  /// Past this no sensible weld is left.
  refused_past : Double?
  /// Where the values come from.
  source : String
  proposed : Bool
  /// Whether `silent` is the user's own.
  user : Bool
}

///|
/// The band with the user's own silent value, when given.
pub fn Band::with_override(self : Band, silent : Double?) -> Band {
  match silent {
    Some(silent) => { ..self, silent, user: true, }
    None => self
  }
}

///|
/// The accuracy of a built bead.
pub const ACCURACY : Double = 0.1

///|
const SQRT_2 = 1.4142135623730951

///|
/// 1/16 in: a fillet's root opening up to it needs no larger leg.
const AWS_FILLET_GAP_SILENT = 1.6

///|
/// 3/16 in: the most root opening a fillet may have.
const AWS_FILLET_GAP_MAX = 5.0

///|
fn least(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// The widest root opening a groove weld bridges between plates `t` thick.
pub fn butt_gap_past(t : Double) -> Double {
  least(2.0 * t, 20.0)
}

///|
fn band(
  silent : Double,
  source : String,
  outside? : Double,
  refused_past? : Double,
  proposed~ : Bool = false,
) -> Band {
  { silent, outside, refused_past, source, proposed, user: false, }
}

///|
fn accuracy(refused_past? : Double) -> Band {
  band(
    ACCURACY,
    "proposed: the accuracy of a built bead",
    refused_past?,
    proposed=true,
  )
}

///|
/// ISO 13920's class B, by the shorter leg.
fn angle(l : Double?) -> Band {
  let l = l.unwrap_or(0.0)
  let minutes = if l <= 400.0 {
    45.0
  } else if l <= 1000.0 {
    30.0
  } else {
    20.0
  }
  band(minutes / 60.0, "ISO 13920:1996 4.2 Table 2, class B", proposed=true)
}

///|
fn beam_angle(level : Level) -> Band {
  let silent = match level {
    B => 1.0
    C => 2.0
    D => 4.0
  }
  band(silent, "ISO 13919-1:2019 Table 1 row 3.2 (508)", outside=4.0)
}

///|
fn fillet_gap_iso(
  aluminium : Bool,
  level : Level,
  t : Double,
  a : Double,
) -> Double {
  if aluminium {
    return match level {
      B => least(0.5 + 0.1 * a, 3.0)
      C => least(0.5 + 0.15 * a, 4.0)
      D => least(1.0 + 0.2 * a, 5.0)
    }
  }
  match (level, t <= 3.0) {
    (B, true) => 0.2 + 0.1 * a
    (C, true) => 0.3 + 0.1 * a
    (D, true) => 0.5 + 0.1 * a
    (B, false) => least(0.5 + 0.1 * a, 2.0)
    (C, false) => least(0.5 + 0.2 * a, 3.0)
    (D, false) => least(1.0 + 0.3 * a, 4.0)
  }
}

///|
/// The most a fillet's convex face `b` wide may stand high.
fn convexity_iso(aluminium : Bool, level : Level, b : Double) -> Double {
  let (k, most) = match level {
    B => (0.1, 3.0)
    C => (0.15, 4.0)
    D => (if aluminium { 0.3 } else { 0.25 }, 5.0)
  }
  least((if aluminium { 1.5 } else { 1.0 }) + k * b, most)
}

///|
fn convexity_aws(w : Double) -> Double {
  let inch = 25.4
  if w <= 5.0 * inch / 16.0 {
    inch / 16.0
  } else if w < inch {
    inch / 8.0
  } else {
    3.0 * inch / 16.0
  }
}

///|
fn high_low_iso(
  aluminium : Bool,
  level : Level,
  t : Double,
  tube : Bool,
) -> Double {
  if aluminium {
    let (k, most, tube_most) = match level {
      B => (0.2, 2.0, 4.0)
      C => (0.3, 4.0, 6.0)
      D => (0.4, 8.0, 10.0)
    }
    return least(k * t, if tube { tube_most } else { most })
  }
  let (k, most, tube_most) = match level {
    B => (0.1, 3.0, 2.0)
    C => (0.15, 4.0, 3.0)
    D => (0.25, 5.0, 4.0)
  }
  if tube {
    least(0.5 * t, tube_most)
  } else if t <= 3.0 {
    0.2 + k * t
  } else {
    least(k * t, most)
  }
}

///|
/// The band for a deviation at a joint of these sizes; none where it does not apply (a fillet's
/// tilt: the bead follows the faces at any angle).
pub fn tolerance(
  family : Family,
  joint : Joint,
  deviation : Deviation,
  sizes : Sizes,
  level : Level,
) -> Band? {
  let { t, reach, tube, .. } = sizes
  let aluminium = family == IsoAluminium
  let iso = (row : String, other : String) => {
    if aluminium {
      "ISO 10042:2018 Table 1 row " + other
    } else {
      "ISO 5817:2023 Table 1 row " + row
    }
  }
  match (joint, deviation) {
    (Fillet, Gap) => {
      if family == Aws {
        return Some(
          band(
            AWS_FILLET_GAP_SILENT,
            "AWS D1.1:2025 7.21.1 (2000: 5.22.1)",
            refused_past=AWS_FILLET_GAP_MAX,
          ),
        )
      }
      let of_leg = reach.map(z => z / SQRT_2)
      guard (if sizes.a is None { of_leg } else { sizes.a }) is Some(a) else {
        return None
      }
      Some(
        band(
          fillet_gap_iso(aluminium, level, t, a),
          iso("3.2 (617)", "3.2 (617)"),
          refused_past=fillet_gap_iso(aluminium, D, t, a),
        ),
      )
    }
    (Fillet, Tilt | Drift | Misalignment) => None
    (Fillet, Convexity) => {
      guard sizes.b is Some(b) else { return None }
      if family == Aws {
        let v = convexity_aws(b)
        return Some(
          band(
            v,
            "AWS D1.1:2025 7.23.1, Table 7.9 Schedule C (2000: 5.24.3)",
            outside=v,
          ),
        )
      }
      Some(
        band(
          convexity_iso(aluminium, level, b),
          iso("1.10 (503)", "1.12 (503)"),
          outside=convexity_iso(aluminium, D, b),
        ),
      )
    }
    (Fillet, Concavity) =>
      Some(
        band(
          ACCURACY,
          iso("1.20 (5213) and AWS D1.1:2025 Table 8.1 (6)", "1.13 (5213)"),
          outside=ACCURACY,
        ),
      )
    (_, Convexity | Concavity) => None
    (Fillet | Butt | Edge, Toe) => Some(accuracy())
    (Butt, Gap) => {
      let past = butt_gap_past(t)
      Some(
        band(
          past,
          "proposed: filled as modelled; outside past AWS D1.1:2025 7.21.4.2's correction limit (2000: 5.22.4.3), also for ISO documents",
          outside=past,
          refused_past=past,
          proposed=true,
        ),
      )
    }
    (Butt | Edge | Plug, Tilt) => Some(angle(sizes.l))
    (Butt, Drift) =>
      Some(
        band(
          25.4 / 16.0,
          "AWS D1.1:2025 Figure 7.3 (2000: Figure 5.3), root opening as fit-up, also for ISO documents",
        ),
      )
    (Butt | Edge, Misalignment) => {
      // An edge stack's proud end takes a butt's high-low by analogy.
      let proposed = joint == Edge
      Some(
        match family {
          Aws => {
            let (v, source) = if tube {
              (least(0.2 * t, 6.0), "AWS D1.1:2025 10.23.1 (2000: 5.22.3.1)")
            } else {
              (least(0.1 * t, 3.0), "AWS D1.1:2025 7.21.3 (2000: 5.22.3)")
            }
            band(v, source, outside=v, proposed~)
          }
          _ =>
            band(
              high_low_iso(aluminium, level, t, tube),
              iso("3.1", "3.1 (507)"),
              outside=high_low_iso(aluminium, D, t, tube),
              proposed~,
            )
        },
      )
    }
    (Edge, Gap) =>
      Some(
        band(
          0.1 * t,
          "proposed: TWI's 10 % of t for thin-sheet fusion joints",
          refused_past?=reach,
          proposed=true,
        ),
      )
    (Plug, Gap) =>
      Some(
        band(
          0.0,
          "Q122: a notice at any gap; AWS D1.1:2025 7.21.1.1 (2000: 5.22.1.1): 2 mm",
          outside=2.0,
        ),
      )
    (Plug, Drift | Toe | Misalignment) => None
    (Resistance, Gap) =>
      Some(
        band(
          ACCURACY,
          "proposed: no standard gives a number (ISO 14373 asks for contact)",
          refused_past=reach.unwrap_or(t),
          proposed=true,
        ),
      )
    (Resistance | Stud, Tilt) => Some(angle(sizes.l))
    (Fusion | Stake, Gap) =>
      Some(
        band(
          0.1 * t,
          "proposed: TWI's 10 % of the top sheet for laser lap welds",
          refused_past?=reach,
          proposed=true,
        ),
      )
    (Fusion | Stake, Tilt) => Some(beam_angle(level))
    (Stake, Toe) => None
    (Stud, Gap) => Some(accuracy(refused_past?=reach))
    (Resistance | Fusion | Stud, Drift | Misalignment) => None
    (Surfacing, Gap | Overlap | Tilt | Misalignment) => None
    _ => Some(accuracy())
  }
}

///|
/// The level a weld's quality names; C when it names none.
pub fn Settings::level(self : Settings) -> Level {
  match self.quality {
    Some(q) =>
      if q.has_suffix("-B") {
        B
      } else if q.has_suffix("-D") {
        D
      } else {
        C
      }
    None => C
  }
}

///|
/// The band for a deviation at a joint of this weld, with the user's own silent value where set.
pub fn Settings::tolerance(
  self : Settings,
  joint : Joint,
  deviation : Deviation,
  sizes : Sizes,
  level : Level,
) -> Band? {
  tolerance(
    Family::of(self.symbol_standard, self.quality),
    joint,
    deviation,
    sizes,
    level,
  ).map(b => b.with_override(self.tolerances.get(deviation.key())))
}
