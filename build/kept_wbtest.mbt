// What `Run::keep` holds from one run of a design to the next.

///|
test "why something can't be made is kept as what is made is" {
  let design = @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"k\",\"units\":\"mm\",\"next_id\":2,\"params\":[],\"features\":[]}",
    ),
  )
  let first = Run::new(design, None)
  let mut asked = 0
  let try_it = (run : Run) => {
    let made = run.keep("a key", () => {
      asked += 1
      raise Failure::NotCovered("this")
    }) catch {
      why => return why.message()
    }
    ignore(made)
    "made"
  }
  let why = try_it(first)
  assert_true(why.contains("this"))
  // the same words again, in this run and in the next, with nothing worked out
  assert_eq(try_it(first), why)
  assert_eq(try_it(Run::new(design, Some(first))), why)
  assert_eq(asked, 1)
  // a run that starts afresh works it out
  assert_eq(try_it(Run::new(design, None)), why)
  assert_eq(asked, 2)
}
