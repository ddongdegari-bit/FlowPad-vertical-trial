set -euo pipefail
if [[ $1 == build ]]; then
  python3 - <<'PY'
from pathlib import Path
src=Path('ios/OpenPadCore/Sources/OpenPadCore/Ink.swift').read_text()
math=src[src.index('    public static let neutralPressure'):src.index('    // MARK: hit testing')]
Path("pressureTrial.swift").write_text("enum Ink {\n"+math+"}\n"+Path("pressure.swift").read_text())
PY
  swiftc -O pressureTrial.swift -o "$RUNNER_TEMP/pressureTrial"
  "$RUNNER_TEMP/pressureTrial"
  # Isolate the simulator project from the source used for the device archive.
  unzip -qo flowpad.zip 'ios/*' -d "$RUNNER_TEMP/rejoin"
  cd "$RUNNER_TEMP/rejoin/ios"
  python3 - <<'PY'
from pathlib import Path
p=Path("project.yml")
y=p.read_text()
y=y[:y.index("  OriginalCore:\n")]+y[y.index("  OpenPad:\n"):]
for target in ["ReferencePad","PriorPad","PriorCore","OriginalCore"]:
    y=y.replace("      - target: "+target+"\n","")
p.write_text(y)
p=Path("OpenPad/App/OpenPadApp.swift")
s=p.read_text()
s=s[s.index("import SwiftUI"):s.index('            if ProcessInfo.processInfo.arguments.contains("-SpeedRef")')]+s[s.index("            else { RootView()"):].replace("            else { RootView()", "            Group { RootView()",1)
p.write_text(s)
# The simulator SDK lacks Metal presentation timestamps.
p=Path("OpenPad/Ink/MetalPenView.swift")
s=p.read_text()
s=s[:s.index("        let stamp = sampleTime ?? CACurrentMediaTime()")]+s[s.index("        cmd.addCompletedHandler"):]
p.write_text(s.replace("let ms = (command.gpuEndTime-command.gpuStartTime)*1000","let ms:Double = 0"))
PY
  "$RUNNER_TEMP/xcodegen/bin/xcodegen" generate
  xcodebuild -project OpenPad.xcodeproj -scheme OpenPad -configuration Debug -destination 'generic/platform=iOS Simulator' ARCHS="$(uname -m)" -derivedDataPath "$RUNNER_TEMP/SD" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES build 2>&1 | tee "$RUNNER_TEMP/sim.log" | grep -E 'error:|BUILD (SUCCEEDED|FAILED)'
  exit 0
fi
if [[ $1 == boot ]]; then
  device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; rows=json.load(sys.stdin)["devices"];print(next(d["udid"] for key in sorted(rows,key=lambda k: "iOS-18" not in k) if "iOS-" in key for d in sorted(rows[key],key=lambda d:"13-inch" not in d["name"]) if "iPad" in d["name"]))')
  echo "PAD_SIM=$device" >> "$GITHUB_ENV"
  xcrun simctl bootstatus "$device" -b
  exit 0
fi
device="$PAD_SIM"
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl install "$device" "$RUNNER_TEMP/SD/Build/Products/Debug-iphonesimulator/FlowPad.app"
id=app.flowpad.vertical
xcrun simctl launch "$device" "$id" -SpeedRejoin
file="$(xcrun simctl get_app_container "$device" "$id" data)/Documents/rejoin.json"
for n in $(seq 1 100); do
  if [ -f "$file" ]; then
    python3 -c 'import json,sys;r=json.load(open(sys.argv[1]));print(r);assert len(r)==20 and r["paperHold91"] and r["paperReuse89"] and r["paperAhead88"] and r["paperEdges87"] and all(r.values())' "$file"
    exit
  fi
  sleep 1
done
exit 1
