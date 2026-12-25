// Ported from untessellator-rs v0.4.0 (commit 5934bc11), deviation.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// How far the mesh is from the surfaces it was fitted with, as parts of its diagonal.

///|
/// Up to this a group of facets is on its surface.
let preflight_dev : Double = 1.0e-5

///|
/// Past this its surface is likely the wrong one.
let doubt_dev : Double = 1.0e-3

///|
/// The most a tolerance may be.
let max_tol : Double = 1.0e-2

///|
/// The distance past which a surface is likely wrong for a tolerance of `on_rel`.
fn doubt_rel(on_rel : Double) -> Double {
  most(doubt_dev, 2.0 * on_rel)
}
