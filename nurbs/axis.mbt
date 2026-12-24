///|
/// One of a pair given per direction, u (0) or v (1): Rust's `[T; 2]` indexed.
fn[T] on(pair : (T, T), d : Int32) -> T {
  if d == 0 {
    pair.0
  } else {
    pair.1
  }
}

///|
/// `pair` with the value along `d` replaced.
fn[T] with_on(pair : (T, T), d : Int32, value : T) -> (T, T) {
  if d == 0 {
    (value, pair.1)
  } else {
    (pair.0, value)
  }
}
