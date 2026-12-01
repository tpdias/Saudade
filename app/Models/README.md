# On-device models

`bossa.aimodel` and `lofi.aimodel` go here. The "Bundle models" build phase
(`app/tools/bundle_models.sh`) copies them into both apps (Mac and iOS).

They are git-ignored (~130 MB each). To make them, put the CC BY fine-tuned checkpoints in
`checkpoints/ccby/bossa` and `checkpoints/ccby/lofi`, then run:

    training/export_app_models.sh

Only models fine-tuned on CC BY data (Lakh MIDI selection + Groove MIDI) belong here: never
the older GigaMIDI fine-tunes (CC BY-NC).
