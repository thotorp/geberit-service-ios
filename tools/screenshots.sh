#!/bin/bash
# Pictures of the app in the simulator. Usage: screenshots.sh <GeberitService.app> <folder>
set -euo pipefail
app=$1
out=$2
bundle=com.thomastorp.geberit-service

phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
phones = [d for r, l in sorted(json.load(sys.stdin)["devices"].items()) if "iOS" in r for d in l]
best = [d for d in phones if d["name"].startswith("iPhone") and d["name"].endswith("Pro")] or phones
print(best[-1]["udid"])')
xcrun simctl boot "$phone"
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$app"
xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3

shot() { # language, locale, page, light or dark
  xcrun simctl ui "$phone" appearance "$4"
  xcrun simctl launch --terminate-running-process "$phone" $bundle -AppleLanguages "($1)" -AppleLocale "$2" -page "$3" >/dev/null
  sleep 2.5
  mkdir -p "$out/$1"
  xcrun simctl io "$phone" screenshot --type=png shot.png 2>/dev/null
  local name=$3
  [ "$4" = dark ] && name=$3-dark
  sips -Z 1300 -s format jpeg -s formatOptions 82 shot.png --out "$out/$1/$name.jpg" >/dev/null
}

shot en en_US home light   # the first start is slow
for page in connect demo home remote maintenance descaling arm lid calibrate armpos filter backup statistics faults symptoms log log-set log-failed log-found settings report guides; do
  shot en en_US $page light
done
for page in home remote faults settings; do shot en en_US $page dark; done
# The report itself, with as many faults as a toilet keeps.
for language in nb_NO ar_SA; do
  shot "${language%_*}" "$language" report-long light
  cp "$(xcrun simctl get_app_container "$phone" $bundle data)"/tmp/geberit-service-report-*.pdf "$out/${language%_*}/report-long.pdf"
done
for language in nb_NO de_DE fr_FR ru_RU ar_SA ta_IN ja_JP fi_FI; do
  for page in home remote maintenance armpos report log settings; do shot "${language%_*}" "$language" $page light; done
done
