#!/bin/zsh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

app="${USAIGE_APP_OUTPUT_PATH:-$root/dist/usAIge.app}"
[[ "$app" == *.app && ! -L "$app" ]] || { echo "App output must be a nonsymlink .app directory" >&2; exit 2; }
app="${app:A}"
if [[ "$app" == "$root/"* && "$app" != "$root/dist/"* ]] || [[ "$app" == /Applications/* || "$app" == /System/* ]]; then
    echo "App output must be a build directory outside repository sources and installed apps" >&2
    exit 2
fi
[[ ! -e "$app" || -d "$app" ]] || { echo "App output is not a directory" >&2; exit 2; }

build_arguments=(build -c release)
build_root="$root/.build"
mac_store_profile="${USAIGE_APP_STORE_PROFILE:-}"
if [[ -n "$mac_store_profile" ]]; then
    [[ -n "${USAIGE_APP_OUTPUT_PATH:-}" && -n "${USAIGE_SWIFT_SCRATCH_PATH:-}" && -s "$mac_store_profile" ]] || {
        echo "The App Store build needs a provisioning profile, explicit app output, and separate Swift scratch path" >&2
        exit 2
    }
    : "${USAIGE_APP_STORE_VERSION:?Set the App Store marketing version}"
    : "${USAIGE_APP_STORE_BUILD:?Set the App Store build number}"
    : "${USAIGE_APP_STORE_SIGNING_IDENTITY:?Set the Apple Distribution signing identity}"
    build_arguments+=(-Xswiftc -DUSAIGE_APP_STORE)
fi
if [[ -n "${USAIGE_SWIFT_SCRATCH_PATH:-}" ]]; then
    build_root="${USAIGE_SWIFT_SCRATCH_PATH:A}"
    build_arguments+=(--scratch-path "$build_root")
fi
if [[ -n "${USAIGE_SWIFT_CACHE_PATH:-}" ]]; then
    build_arguments+=(--cache-path "${USAIGE_SWIFT_CACHE_PATH:A}")
fi
if [[ -n "${USAIGE_SWIFT_SCRATCH_PATH:-}${USAIGE_SWIFT_CACHE_PATH:-}" ]]; then
    build_arguments+=(--disable-sandbox)
fi
swift "${build_arguments[@]}"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/ThirdPartyNotices"
cp "$build_root/release/usAIge" "$app/Contents/MacOS/usAIge"
cp "$root/Sources/UsageHUD/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$root/Sources/UsageHUD/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
cp "$root/Sources/UsageHUD/Resources/ReleaseNotes.json" "$app/Contents/Resources/ReleaseNotes.json"
cp -R "$root/Sources/UsageHUD/Resources/ToolMarks" "$app/Contents/Resources/ToolMarks"
for language in en zh-Hans-SG; do
    cp -R "$root/Sources/UsageHUD/Translations/$language.lproj" "$app/Contents/Resources/"
    plutil -lint "$app/Contents/Resources/$language.lproj/Localizable.strings"
done
if [[ -n "$mac_store_profile" ]]; then
    info="$app/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string com.richardq.usaige "$info"
    plutil -replace CFBundleShortVersionString -string "$USAIGE_APP_STORE_VERSION" "$info"
    plutil -replace CFBundleVersion -string "$USAIGE_APP_STORE_BUILD" "$info"
    plutil -replace LSMinimumSystemVersion -string 14.0 "$info"
    plutil -insert LSApplicationCategoryType -string public.app-category.developer-tools "$info"
    plutil -insert NSHumanReadableCopyright -string 'Copyright © 2026 RichardZhengQuan' "$info"
    plutil -insert ITSAppUsesNonExemptEncryption -bool false "$info"
    plutil -remove UpdateManifestURLs "$info"
    for location in Documents Desktop Downloads; do
        plutil -remove "NS${location}FolderUsageDescription" "$info"
    done
    cp "$mac_store_profile" "$app/Contents/embedded.provisionprofile"
    cp "$root/Apple/Config/Mac-PrivacyInfo.xcprivacy" "$app/Contents/Resources/PrivacyInfo.xcprivacy"
else
    mkdir -p "$app/Contents/Resources/ClaudeUsageBridge/.claude-plugin" "$app/Contents/Resources/ClaudeUsageBridge/hooks"
    mkdir -p "$app/Contents/Resources/.claude-plugin"
    cp "$root/Integrations/.claude-plugin/marketplace.json" "$app/Contents/Resources/.claude-plugin/marketplace.json"
    cp "$root/Integrations/ClaudeUsageBridge/.claude-plugin/plugin.json" "$app/Contents/Resources/ClaudeUsageBridge/.claude-plugin/plugin.json"
    cp "$root/Integrations/ClaudeUsageBridge/hooks/hooks.json" "$root/Integrations/ClaudeUsageBridge/hooks/register.mjs" "$app/Contents/Resources/ClaudeUsageBridge/hooks/"
fi
cp "$root/Sources/CZstd/LICENSE.txt" "$app/Contents/Resources/ThirdPartyNotices/Zstandard.txt"
cp "$root/Sources/UsageHUD/Resources/ThirdPartyNotices/DriftClouds.txt" "$app/Contents/Resources/ThirdPartyNotices/DriftClouds.txt"

plutil -lint "$app/Contents/Info.plist"
test -x "$app/Contents/MacOS/usAIge"
test -s "$app/Contents/Resources/AppIcon.icns"
test -s "$app/Contents/Resources/ReleaseNotes.json"
test -s "$app/Contents/Resources/ThirdPartyNotices/Zstandard.txt"
for mark in ChatGPT Claude Cursor Grok Gemini JetBrains Windsurf GitHubCopilot Cline OpenCode; do
    test -s "$app/Contents/Resources/ToolMarks/ToolMark$mark.png"
done
xattr -cr "$app"
if [[ -n "$mac_store_profile" ]]; then
    codesign --force --sign "$USAIGE_APP_STORE_SIGNING_IDENTITY" \
        --entitlements "$root/Apple/Config/Mac-AppStore.entitlements" "$app"
else
    codesign --force --sign - "$app"
fi
xattr -cr "$app"
codesign --verify --deep --strict "$app"

echo "$app"
