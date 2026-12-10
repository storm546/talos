## Twente front jump

`twente-cmj-front.mp4` is adapted from Huawei Wang, *RGB data [front and side views] of the wearable system validation study*. The source is licensed under [Creative Commons Attribution 4.0](https://creativecommons.org/licenses/by/4.0/). [Zenodo · DOI 10.5281/zenodo.6644593](https://doi.org/10.5281/zenodo.6644593)

The source archive member is `Videos_anonymized/Subj04/jump_front_anonymized.avi` (CRC-32 `47efeb31`). The fixture takes source frames 160 through 239 inclusive, around the first jump used in the existing front-view landmark reference. It rescales them from 1920 × 1088 to 720 × 408, encodes H.264 with no B-frames or audio, and starts the 33 fps presentation timeline at zero. Fixture time zero corresponds to frame 160 in the source video (about 4.848 seconds). These are video presentation timestamps. The recorded force-sensor timeline has a separate alignment. [Landmark reference](../../core/src/test/resources/learned/README.md)

SHA-256 `dab95e1890a38488829738579ba644a78bef2f877c75b49f91f5ccc2b471c53c`.

Talos Android 1.4.0-beta49 debug import on the stormnode2 Android emulator processed all 80 frames with the Heavy pose model on December 9, 2026. Its CMJ result was 33.01 fps, 344.79 ms flight time, 14.58 cm estimated height, 1848 ms initial contact on the trimmed clip, and 0.97 tracking quality. Both knees had contact measurements. The Android result had no warnings. The iOS test allows two source frames for contact and flight estimates and 5.6 cm of corresponding variation in height. It also checks the height against the flight-time equation. These are cross-client comparison values from the same clip.
