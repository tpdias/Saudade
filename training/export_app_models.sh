#!/bin/sh
# Exports the CC BY fine-tuned checkpoints (checkpoints/ccby/<style>) to int8 Core AI models
# in app/Models/<style>.aimodel, which the Xcode build bundles into the app.
# Usage (from the repo root): training/export_app_models.sh [checkpoint-root]
set -eu
cd "$(dirname "$0")/.."
root="${1:-checkpoints/ccby}"
tmp="exports/app-models"
mkdir -p exports "$tmp" app/Models

for style in bossa lofi; do
    [ -d "$root/$style" ] || { echo "missing $root/$style" >&2; exit 1; }
    (cd training && ../.venv/bin/python export_coreai.py --source "../$root/$style" \
        --export-only --quantize int8 --out-dir "../$tmp")
    rm -rf "app/Models/$style.aimodel"
    mv "$tmp/$style-int8.aimodel" "app/Models/$style.aimodel"
    du -sh "app/Models/$style.aimodel"
done
