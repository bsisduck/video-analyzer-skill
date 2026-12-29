# Transcription Guide

Only non-obvious details. Claude knows how to use Whisper.

## Order of Preference

1. **Existing subtitles** — embedded text streams (`extract-subtitles.sh`) or a sidecar `.srt`/`.vtt` next to the video. Instant, and usually more accurate than re-transcribing.
2. **Cohere Transcribe 2.0** — Apple Silicon, 14 languages. The most accurate in our Polish test; needs `WHISPER_LANGUAGE`.
3. **mlx-whisper** — Apple Silicon only. Runs `whisper-large-v3-turbo` on the GPU.
4. **openai-whisper** — any platform.

`extract-audio.sh` picks between 2, 3 and 4 itself (`WHISPER_BACKEND=auto`), using what is installed. Cohere comes first only when `WHISPER_LANGUAGE` is one of ar, de, el, en, es, fr, it, ja, ko, nl, pl, pt, vi, zh, because it cannot report an unsupported language and writes wrong text instead. Without a language, Cohere is used only if no Whisper CLI is installed. **Set `WHISPER_LANGUAGE` whenever the language is known.**

Benchmark on an M2 Max, 10 minutes of clean read speech (FLEURS) per language, word error rate and total run time. Small test; noisy or multi-speaker audio was not measured:

| Model | Polish | English | Time (pl / en) |
|---|---|---|---|
| Cohere 2.0 | 4.1% | 3.5% | 52 / 37 s |
| Cohere 2.0 Nano | 6.9% | 4.2% | 22 / 17 s |
| Whisper large-v3-turbo (mlx) | 5.4% | 5.3% | 24 / 16 s |
| Whisper base (openai, CPU) | 28.7% | 10.2% | 217 / 351 s |

## Backends

| Backend | Install | Model used | Notes |
|---------|---------|------------|-------|
| `cohere` | `uv tool install mlx-audio` | `CohereLabs/cohere-transcribe-2.0` (4 GB download). `COHERE_MODEL=CohereLabs/cohere-transcribe-2.0-nano` is faster (0.9 GB) | The `whisper_model` argument is ignored. Writes only `audio.json` |
| `mlx` | `uv tool install mlx-whisper` | `mlx-community/whisper-large-v3-turbo` (override with `WHISPER_MLX_MODEL`) | The `whisper_model` argument is ignored. With `WHISPER_BACKEND=mlx` and no install, the script falls back to `uvx --from mlx-whisper`, which downloads the package on first use |
| `openai` | `pip install -U openai-whisper` | The `whisper_model` argument | `base` for long videos (speed), `medium` for short ones (accuracy), `turbo` if the release supports it |
| `none` | — | — | Audio, silence and volume only |

The first run of any model downloads it (tiny ~75 MB, large-v3-turbo ~1.6 GB).

## Gotchas

- Use `transcript.txt`. Its timestamps are absolute video time. Whisper's own `audio.json`/`audio.srt`/`audio.vtt` start at 0 from the beginning of the extracted range (`time_offset_seconds` in `audio_metadata.json`).
- `silence.txt` is also relative to `time_offset_seconds`.
- openai-whisper needs Python 3.10-3.12 (not 3.13+). If the system Python is too new, Whisper may live under an older one (check `which whisper`).
- openai-whisper releases before 2023 have no `--output_format` and no JSON output. The script detects this and builds `transcript.txt` from the `.srt` instead, but the language is then reported as `unknown`. Upgrade when you can.
- A stale openai-whisper can also crash outright against newer dependencies. The script then exits with code `3` and sets `transcription_error` in `audio_metadata.json`; the WAV, silence and volume files are still valid.
- Auto-detection picks the wrong language on short or music-heavy clips. Set `WHISPER_LANGUAGE` (e.g. `pl`) when the language is known.
- Both Whisper backends run with `condition_on_previous_text` off. With it on, large-v3-turbo can lock onto one sentence and repeat it for the rest of a long recording.
- Whisper invents text over silence and music ("Thank you for watching"). Cross-check suspicious lines against `silence.txt`.
- Image-based subtitle formats (DVD, Blu-ray PGS) cannot be extracted as text; `video-info.sh` leaves them out of `subtitle_streams`.

## Troubleshooting

- **Exit code 3**: read `transcription_error`, fix or switch backend (`WHISPER_BACKEND=mlx` or `openai`), or continue visual-only
- **Out of memory**: use `base` (openai) or `WHISPER_MLX_MODEL=mlx-community/whisper-base-mlx`
- **Bad accuracy**: set `WHISPER_LANGUAGE`, or use `medium`/`turbo`
- **No audio detected**: `has_audio` is false in `video-info.sh`; `extract-audio.sh` exits 0 with `has_audio: false`
