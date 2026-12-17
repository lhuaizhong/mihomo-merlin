#!/bin/sh

# Build a KoolCenter offline package. The directory name is part of the
# software-center protocol, so it must match the module name used by the
# Module_<name>.asp file.

set -eu
export COPYFILE_DISABLE=1

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PACKAGE_NAME=mihomomerlin
OUTPUT="$SCRIPT_DIR/${PACKAGE_NAME}.tar.gz"
if [ "${UPGRADE_ONLY:-0}" = 1 ]; then
    mkdir -p "$SCRIPT_DIR/upgrade"
    OUTPUT="$SCRIPT_DIR/upgrade/${PACKAGE_NAME}.tar.gz"
fi
STAGING=$(mktemp -d "${TMPDIR:-/tmp}/${PACKAGE_NAME}.XXXXXX")

cleanup() {
    rm -rf "$STAGING"
}
trap cleanup EXIT INT TERM

mkdir -p "$STAGING/$PACKAGE_NAME" \
    "$STAGING/$PACKAGE_NAME/bin32" \
    "$STAGING/$PACKAGE_NAME/dashboard" \
    "$STAGING/$PACKAGE_NAME/res" \
    "$STAGING/$PACKAGE_NAME/scripts" \
    "$STAGING/$PACKAGE_NAME/webs"

# Keep the archive limited to files used by the plugin. In particular, do not
# include the Git checkout, local metadata, or an old archive.
cp -p "$SCRIPT_DIR/.valid" "$STAGING/$PACKAGE_NAME/.valid"
cp -p "$SCRIPT_DIR/install.sh" "$STAGING/$PACKAGE_NAME/install.sh"
cp -p "$SCRIPT_DIR/uninstall.sh" "$STAGING/$PACKAGE_NAME/uninstall.sh"
cp -p "$SCRIPT_DIR/version" "$STAGING/$PACKAGE_NAME/version"
cp -p "$SCRIPT_DIR/webs/Module_mihomomerlin.asp" "$STAGING/$PACKAGE_NAME/webs/Module_mihomomerlin.asp"
cp -p "$SCRIPT_DIR/res/icon-mihomomerlin.png" "$STAGING/$PACKAGE_NAME/res/icon-mihomomerlin.png"
cp -p "$SCRIPT_DIR/scripts/"*.sh "$STAGING/$PACKAGE_NAME/scripts/"
if [ "${UPGRADE_ONLY:-0}" = 1 ]; then
    if command -v md5sum >/dev/null 2>&1; then
        md5sum "$SCRIPT_DIR/bin32/mihomo.gz" | awk '{print $1}' > "$STAGING/$PACKAGE_NAME/core.md5"
    else
        md5 -q "$SCRIPT_DIR/bin32/mihomo.gz" > "$STAGING/$PACKAGE_NAME/core.md5"
    fi
else
    cp -p "$SCRIPT_DIR/bin32/mihomo.gz" "$STAGING/$PACKAGE_NAME/bin32/mihomo.gz"
    cp -R "$SCRIPT_DIR/geodata" "$STAGING/$PACKAGE_NAME/"
    cp -R "$SCRIPT_DIR/dashboard/metacubexd" "$STAGING/$PACKAGE_NAME/dashboard/"
fi

chmod 755 "$STAGING/$PACKAGE_NAME/install.sh" "$STAGING/$PACKAGE_NAME/uninstall.sh" \
    "$STAGING/$PACKAGE_NAME/scripts/"*.sh

tar -czf "$OUTPUT" -C "$STAGING" "$PACKAGE_NAME"

ARCHIVE_ROOTS=$(tar -tzf "$OUTPUT" | awk -F/ 'NF { print $1 }' | sort -u)
if [ "$ARCHIVE_ROOTS" != "$PACKAGE_NAME" ]; then
    echo "打包失败：安装包根目录不是 $PACKAGE_NAME" >&2
    exit 1
fi

for required in \
    "$PACKAGE_NAME/install.sh" \
    "$PACKAGE_NAME/.valid" \
    "$PACKAGE_NAME/webs/Module_mihomomerlin.asp" \
    "$PACKAGE_NAME/scripts/mihomomerlin_config.sh"; do
    if ! tar -tzf "$OUTPUT" | grep -Fxq "$required"; then
        echo "打包失败：缺少 $required" >&2
        exit 1
    fi
done

echo "已生成 $OUTPUT"
ls -lh "$OUTPUT"
if command -v md5sum >/dev/null 2>&1; then
    md5sum "$OUTPUT"
else
    md5 "$OUTPUT"
fi
