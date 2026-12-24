# test-part.sh TARGET PART: the tests of a part of the packages. What no part names is in "rest".
set -e
sketches="sketch sketchedit"
cuts="boolean dress"
walls="faces loft network step surfaces tess"
case $2 in
  build) list="build" ;;
  sketches) list="$sketches" ;;
  cuts) list="$cuts" ;;
  walls)
    list=""
    for d in $walls; do [ ! -d "$d" ] || list="$list $d"; done ;;
  rest)
    list="demo/engine"
    for d in */; do
      d=${d%/}
      { [ -f "$d/moon.pkg" ] || [ -f "$d/moon.pkg.json" ]; } || continue
      case " build $sketches $cuts $walls " in *" $d "*) ;; *) list="$list $d" ;; esac
    done ;;
  *) echo "no part $2" >&2; exit 1 ;;
esac
echo "$list"
moon test $list --target "$1"
