#!/bin/bash
# 发布打包:构建 → zip → SHA256 →(可选)创建 GitHub Release。
# 用法:Scripts/release.sh [tag] [--publish]
#   tag        如 v1.1.0;省略则只本地打包
#   --publish  创建正式 Release(默认 Draft)
set -euo pipefail
cd "$(dirname "$0")/.."

TAG=""
PUBLISH=0
for arg in "$@"; do
    case "$arg" in
        --publish) PUBLISH=1 ;;
        v*) TAG="$arg" ;;
        *) echo "release: 未知参数: $arg" >&2; exit 1 ;;
    esac
done

bash Scripts/package_app.sh

VERSION="$( (cat VERSION 2>/dev/null || true) | tr -d '[:space:]' )"
if [ -z "$VERSION" ]; then
    echo "release: 缺少 VERSION 文件或内容为空" >&2
    exit 1
fi
BUILT="$(plutil -extract CFBundleShortVersionString raw "HF Hub.app/Contents/Info.plist")"
if [ "$VERSION" != "$BUILT" ]; then
    echo "release: VERSION($VERSION) 与构建产物($BUILT)不一致,请检查 package_app.sh" >&2
    exit 1
fi
NAME="HFHub-${VERSION}"
mkdir -p dist
rm -f "dist/${NAME}.zip" dist/SHA256SUMS.txt
ditto -c -k --keepParent "HF Hub.app" "dist/${NAME}.zip"
shasum -a 256 "dist/${NAME}.zip" | tee dist/SHA256SUMS.txt

echo "产物:"
ls -la dist/

if [ -n "$TAG" ]; then
    if [ "$TAG" != "v${VERSION}" ]; then
        echo "release: tag $TAG 与 VERSION 文件($VERSION)不一致,请先更新 VERSION 并重新打 tag" >&2
        exit 1
    fi
    NOTES="HF Hub ${VERSION}

说明:bundle 为 ad-hoc 签名,首次打开请右键 → 打开,或执行 xattr -dr com.apple.quarantine \"HF Hub.app\""
    if [ "$PUBLISH" -eq 1 ]; then
        gh release create "$TAG" "dist/${NAME}.zip" dist/SHA256SUMS.txt --title "$TAG" --notes "$NOTES"
    else
        gh release create "$TAG" "dist/${NAME}.zip" dist/SHA256SUMS.txt --title "$TAG" --notes "$NOTES" --draft
    fi
    echo "Release $TAG 已创建。"
fi
