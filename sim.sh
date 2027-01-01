set -euo pipefail
cd ios
device=$(xcrun simctl list devices available -j | python3 -c 'import sys,json;print(next(x["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "iOS" in k for x in v if "iPad" in x["name"]))')
xcrun simctl boot "$device" || xcrun simctl bootstatus "$device" -b
xcodebuild -project OpenPad.xcodeproj -scheme OpenPad -configuration Release -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$RUNNER_TEMP/SD" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES build 2>&1 | tee "$RUNNER_TEMP/sim.log" | grep -E 'error:|BUILD (SUCCEEDED|FAILED)'
xcrun simctl install "$device" "$RUNNER_TEMP/SD/Build/Products/Release-iphonesimulator/FlowPad.app"
id=app.flowpad.vertical
xcrun simctl launch "$device" "$id" -SpeedRejoin
file="$(xcrun simctl get_app_container "$device" "$id" data)/Documents/rejoin.json"
for n in $(seq 1 100); do
  if [ -f "$file" ]; then
    python3 -c 'import json,sys;r=json.load(open(sys.argv[1]));print(r);assert len(r)==10 and all(r.values())' "$file"
    exit
  fi
  sleep 1
done
exit 1
