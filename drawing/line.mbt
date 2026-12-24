// Ported from crates/geom/src/paper/line.rs: what a line on a drawing shows, and the width
// ISO 128-20 gives it in a line group.

///|
/// A line group, named by its wide line's width in millimetres.
#derive(Eq, @debug.Debug)
pub(all) enum LineGroup {
  Mm0_25
  Mm0_35
  Mm0_5
  Mm0_7
  Mm1
  Mm1_4
  Mm2
}

///|
/// The line groups, smallest first.
pub let line_groups : ReadOnlyArray[LineGroup] = [
  Mm0_25,
  Mm0_35,
  Mm0_5,
  Mm0_7,
  Mm1,
  Mm1_4,
  Mm2,
]

///|
/// The name a group is stored and asked for by.
pub fn LineGroup::name(self : LineGroup) -> String {
  match self {
    Mm0_25 => "0.25"
    Mm0_35 => "0.35"
    Mm0_5 => "0.5"
    Mm0_7 => "0.7"
    Mm1 => "1"
    Mm1_4 => "1.4"
    Mm2 => "2"
  }
}

///|
pub fn LineGroup::of_name(name : String) -> LineGroup? {
  line_groups.iter().find_first(group => group.name() == name)
}

///|
/// Its wide and narrow lines' widths, in millimetres.
fn LineGroup::widths(self : LineGroup) -> (Double, Double) {
  match self {
    Mm0_25 => (0.25, 0.13)
    Mm0_35 => (0.35, 0.18)
    Mm0_5 => (0.5, 0.25)
    Mm0_7 => (0.7, 0.35)
    Mm1 => (1.0, 0.5)
    Mm1_4 => (1.4, 0.7)
    Mm2 => (2.0, 1.0)
  }
}

///|
/// The width of a visible edge.
pub fn LineGroup::wide(self : LineGroup) -> Double {
  self.widths().0
}

///|
/// The width of hidden edges, centre lines and thin lines.
pub fn LineGroup::narrow(self : LineGroup) -> Double {
  self.widths().1
}

///|
/// A hidden line's dash and gap: 12 and 3 widths of the narrow line.
fn LineGroup::hidden_dashes(self : LineGroup) -> Array[Double] {
  let d = self.narrow()
  [12.0 * d, 3.0 * d]
}
