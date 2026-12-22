#!/bin/bash
# Run the Objective-C backport runtime (Runtime/*.m) off device, against the small UIKit and CoreText stand-ins in
# runtime-host/. This checks the runtime's own logic; it says nothing about how Apple's UIKit answers it.
# Usage: run-runtime-host-tests.sh OBJC_CC OUT
#   OBJC_CC  a clang driver that compiles and links blocks + ARC Objective-C against a host Foundation (GNUstep on Linux)
#   OUT      a new directory for the programs
set -euo pipefail
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P); H="$HERE/runtime-host"; R="$HERE/../Runtime"
[ "$#" = 2 ] || { echo 'Usage: run-runtime-host-tests.sh OBJC_CC OUT' >&2; exit 2; }
CC=$1; OUT=$2
mkdir "$OUT"
"$CC" -g -I "$H" -c "$H/CoreTextStandIn.m" -o "$OUT/CoreTextStandIn.o"
status=0
run() {  # name, runtime sources, extra compiler flags; then one run per remaining argument
  local name=$1 sources=() source; shift
  for source in $1; do sources+=("$R/$source"); done; shift
  local flags=$1 program="$OUT/$name$1"; shift
  # shellcheck disable=SC2086
  "$CC" -g -fobjc-arc $flags -I "$H" -I "$R" -include "$R/UICObjCCompatibility.h" \
    "$H/UIKitStandIn.m" "$H/${name}_test.m" "${sources[@]}" "$OUT/CoreTextStandIn.o" -o "$program"
  local mode
  for mode in "$@"; do "$program" $mode || status=1; done
}
run refresh_control UICRefreshControl.m '' ''
run label_text UICLabelAttributedText.m '' ''
run bootstrap UICAutoLayoutBootstrap.m '' '' super
run trait UICTraitCollection.m '' ''
run trait UICTraitCollection.m -DNATIVE_TRAITS ''
run activity UIActivityViewControllerBackport.m '' ''
run scene 'UICSceneLifecycle.m UICTraitCollection.m' '' ''
ALL='UIKitBackports.m UICAutoLayoutBootstrap.m UICRefreshControl.m UICTraitCollection.m UICSceneLifecycle.m
  UICAppearanceContainment.m UICLabelAttributedText.m'
run core "$ALL" '' ''
run core "$ALL" -DIOS6 ''
exit $status
