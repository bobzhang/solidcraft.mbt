// What one placement of a component means in a bill of materials, and what a row's placements
// add up to. Ported from `crates/doc/src/bom/quantity.rs`.

///|
/// What one placement of a component counts.
#derive(Eq, Debug)
pub(all) enum Amount {
  Pieces(Double)
  /// Millimetres.
  Length(Double)
}

///|
#derive(Eq, Debug)
pub(all) enum Quantity {
  /// None of its definitions has a quantity: its count says it all.
  Count
  Pieces(Double)
  /// Millimetres.
  Length(Double)
  /// Pieces and lengths, which can't be added.
  Mixed
  /// A quantity that doesn't come to one.
  Invalid
}

///|
/// What placements add up to, from each one's amount: the outer none without a quantity (one
/// piece), the inner one where its quantity doesn't come to one.
fn add_up(amounts : Array[Amount??]) -> Quantity {
  let mut pieces : Double? = None
  let mut length : Double? = None
  let mut typed = false
  for amount in amounts {
    match amount {
      None => pieces = Some(pieces.unwrap_or(0.0) + 1.0)
      Some(None) => return Invalid
      Some(Some(Pieces(n))) => {
        pieces = Some(pieces.unwrap_or(0.0) + n)
        typed = true
      }
      Some(Some(Length(mm))) => {
        length = Some(length.unwrap_or(0.0) + mm)
        typed = true
      }
    }
  }
  if !typed {
    return Count
  }
  match (pieces, length) {
    (Some(_), Some(_)) => Mixed
    (None, Some(mm)) => Length(mm)
    (n, None) => Pieces(n.unwrap_or(0.0))
  }
}

///|
/// What the placements in one parent add up to, read as the row's `total` is, from each
/// parent's amounts. Parents that hold different amounts have no one quantity.
fn in_one(total : Quantity, parents : Array[Array[Amount??]]) -> Quantity {
  if total is (Count | Mixed | Invalid) {
    return total
  }
  // Amounts added up in another order differ in their last bits.
  let same = (a : Double, b : Double) => {
    (a - b).abs() <= 1.0e-9 * Double::max(a.abs(), b.abs())
  }
  let mut first : Quantity? = None
  for amounts in parents {
    let one = match (total, add_up(amounts)) {
      (Pieces(_), Count) => Quantity::Pieces(amounts.length().to_double())
      (_, one) => one
    }
    match (first, one) {
      (None, _) => first = Some(one)
      (Some(Pieces(a)), Pieces(b)) | (Some(Length(a)), Length(b)) if same(a, b) =>
        ()
      _ => return Mixed
    }
  }
  first.unwrap_or(total)
}
