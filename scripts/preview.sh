#!/bin/sh
# Debug screenshots without touching the running app: scripts/preview.sh scene state look [out.png]
# scene: panel general lid agents screen about welcome · state: on timed agents off hot setup · look: dark light
# Run scripts/build-debug.sh first. BACKDROP=picture.jpg puts the window over a desktop picture.
cd "$(dirname "$0")/.."
OUT=${4:-design/shots/$1-$2-$3.png}
# Outside ~/Documents, so macOS never asks for folder access
DIR="${TMPDIR%/}/doubleshot-preview"; mkdir -p "$DIR"
APP="$DIR/Preview.app"
if [ ! -d "$APP" ] || [ .build/debug/DoubleShot -nt "$APP/Contents/MacOS/DoubleShot" ]; then
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    cp .build/debug/DoubleShot "$APP/Contents/MacOS/DoubleShot"
    cp Resources/MenuBar/*.png "$APP/Contents/Resources/"
    cp Resources/Glasses/*.png "$APP/Contents/Resources/"
    # Its own id, so it has its own settings and never meets the real app; no URL scheme either
    sed -e "s/__VERSION__/$(cat VERSION)/" -e "s/__BUILD__/1/" -e "s/com.noahelhadedy.DoubleShot/com.noahelhadedy.DoubleShot.preview/" Resources/Info.plist > "$APP/Contents/Info.plist"
    plutil -remove CFBundleURLTypes "$APP/Contents/Info.plist"
    xcrun actool Resources/AppIcon.icon Resources/Colors.xcassets --accent-color AccentColor --compile "$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
        --minimum-deployment-target 14.0 --output-partial-info-plist "$(mktemp)" >/dev/null
    codesign --force --sign - "$APP" 2>/dev/null
fi
LOG=$(mktemp)
cp "${DS_ICON:-Resources/AppIcon.png}" "$DIR/icon.png"
[ -n "$BACKDROP" ] && cp "$BACKDROP" "$DIR/back.jpg"
open -n --stdout "$LOG" --env DS_PREVIEW="$1" --env DS_STATE="$2" --env DS_LOOK="$3" --env DS_QUIET="$QUIET" --env DS_FRONT="$FRONT" --env DS_BRIGHT="${BRIGHT:-0}" \
    --env DS_ICON="$DIR/icon.png" --env DS_BACKDROP="${BACKDROP:+$DIR/back.jpg}" "$APP"
for _ in $(seq 60); do [ -s "$LOG" ] && break; sleep 0.1; done
read -r ID REGION < "$LOG"
if [ -n "$REGION" ]; then screencapture -x -R "$REGION" "$OUT"; else screencapture -x -o -l "$ID" "$OUT"; fi
pkill -f doubleshot-preview/Preview.app
echo "$OUT $ID $REGION"
