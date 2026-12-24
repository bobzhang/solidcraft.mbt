// The groove of a modelled thread.

///|
fn Run::cut_thread(
  _ : Run,
  _ : Feature,
  _ : ThreadOn,
  _ : ThreadAsk,
) -> Unit raise Failure {
  raise NotCovered("a modelled thread")
}
