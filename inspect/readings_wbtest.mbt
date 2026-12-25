///|
/// Copies that are put away are made again as they were.
test "copies put away" {
  let block = (x : Double) => {
    @primitives.make_box(
      @values.vec3(x, 0.0, 0.0),
      @values.vec3(x + 2.0, 3.0, 4.0),
    ).brep
  }
  let own = @between.Solid::of(block(0.0))
  let shelf = Shelf::new(1)
  let mut made = 0
  let copies = Array::makei(5, i => {
    let x = 10.0 * i.to_double()
    let there = block(x)
    let copy : Copy = {
      shelf,
      make: () => {
        made += 1
        own.moved(there, p => p + @values.vec3(x, 0.0, 0.0))
      },
      made: None,
      asked: 0,
      kits: Map([]),
    }
    copy
  })
  let gaps = () => {
    Array::makei(4, i => {
      copies[i].solid().mesh_gap(copies[i + 1].solid(), 100.0)
    })
  }
  let first = gaps()
  assert_eq(first, [Some(8.0), Some(8.0), Some(8.0), Some(8.0)])
  assert_eq(gaps(), first)
  // Never more than the two that are looked at, so the second round made all five again.
  assert_true(shelf.copies.length() <= 2)
  assert_eq(shelf.weight, 24)
  assert_eq(made, 10)
  let (lo, hi) = own.box_at(p => p + @values.vec3(1.0, 1.0, 1.0))
  assert_eq(
    (lo.x, lo.y, lo.z, hi.x, hi.y, hi.z),
    (1.0, 1.0, 1.0, 3.0, 4.0, 5.0),
  )
}
