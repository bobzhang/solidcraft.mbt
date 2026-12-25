// New in this port: the flat's planar booleans for other packages.

///|
/// `a` with `b` added (`union`) or taken away: regions of lines, arcs and free curves. The regions
/// of `a` must not overlap each other, nor those of `b`. Points nearer than 1e-7 are one.
pub fn flat_combine(
  a : Array[@values.Region2],
  b : Array[@values.Region2],
  union~ : Bool,
) -> Array[@values.Region2] raise SheetError {
  combine(a, b, union)
}
