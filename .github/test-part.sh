# test-part.sh TARGET PART: the tests of a part of the packages. What no part names is in "rest".
set -e
solids="boolean dress faces loft step surfaces tess"
case $2 in
  build) list="build" ;;
  solids) list="$solids" ;;
  rest)
    list="demo/engine"
    for d in */; do
      d=${d%/}
      { [ -f "$d/moon.pkg" ] || [ -f "$d/moon.pkg.json" ]; } || continue
      case " build $solids " in *" $d "*) ;; *) list="$list $d" ;; esac
    done ;;
esac
echo "$list"
moon test $list --target "$1"
