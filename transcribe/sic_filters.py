"""Shared ffmpeg filter chain for postprocessing recordings before transcription.

Pipeline: highpass 80Hz → afftdn (denoise) → speechnorm → loudnorm (-16 LUFS)
          → silence trim (both ends).
"""

FILTERS = ",".join([
    "highpass=f=80",
    "afftdn=nf=-20",
    "speechnorm=e=12.5:r=0.0001:l=1",
    "loudnorm=I=-16:TP=-1.5:LRA=11",
    "silenceremove=start_periods=1:start_silence=0.1:start_threshold=-50dB:detection=peak",
    "areverse",
    "silenceremove=start_periods=1:start_silence=0.1:start_threshold=-50dB:detection=peak",
    "areverse",
])
