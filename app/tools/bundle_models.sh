#!/bin/sh
# Xcode build phase: copies the on-device music models from app/Models/ into the app bundle,
# where ModelFiles (Services/OnDeviceGeneratorClient.swift) finds them as <style>.aimodel.
#
# The models are ~130 MB each, too big for git, so app/Models/ is git-ignored. Fill it with
# training/export_app_models.sh (exports the CC BY fine-tunes). Without them the app still
# builds; it shows "The on-device music model isn't in this build." and a warning appears here.
set -eu

src="${SRCROOT}/Models"
dst="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
mkdir -p "$dst"

for style in bossa lofi; do
    if [ -d "$src/$style.aimodel" ]; then
        rm -rf "$dst/$style.aimodel"
        cp -R "$src/$style.aimodel" "$dst/$style.aimodel"
    else
        echo "warning: app/Models/$style.aimodel is missing, so this build has no $style model. Run training/export_app_models.sh."
    fi
done
