#!/usr/bin/env python3
"""Generate GpsNav Italian neural voice packs as MP3 clips."""

from __future__ import annotations

import argparse
import asyncio
import sys
from pathlib import Path

try:
    import edge_tts
except ImportError as exc:  # pragma: no cover
    raise SystemExit("edge-tts is required. Install with: python3 -m pip install --user edge-tts") from exc


CLIPS: dict[str, str] = {
    "start": "Tutto pronto, partiamo! Guida con calma.",
    "arrived": "Sei arrivato a destinazione. Buon arrivo!",
    "rerouting": "Ricalcolo il percorso più veloce.",
    "keep_straight": "Prosegui dritto.",
    "turn_left": "Gira a sinistra.",
    "turn_right": "Gira a destra.",
    "slight_left": "Tieni leggermente la sinistra.",
    "slight_right": "Tieni leggermente la destra.",
    "sharp_left": "Svolta stretta a sinistra.",
    "sharp_right": "Svolta stretta a destra.",
    "keep_left": "Mantieni la sinistra.",
    "keep_right": "Mantieni la destra.",
    "uturn": "Fai inversione a U appena possibile.",
    "roundabout_1": "Alla rotonda, prendi la prima uscita.",
    "roundabout_2": "Alla rotonda, prendi la seconda uscita.",
    "roundabout_3": "Alla rotonda, prendi la terza uscita.",
    "roundabout_4": "Alla rotonda, prendi la quarta uscita.",
    "roundabout_generic": "Entra nella rotonda e segui il percorso.",
    "exit_highway": "Prendi l'uscita.",
    "merge": "Immettiti sulla strada.",
    "in_50m": "Tra cinquanta metri,",
    "in_100m": "Tra cento metri,",
    "in_200m": "Tra duecento metri,",
    "in_300m": "Tra trecento metri,",
    "in_500m": "Tra cinquecento metri,",
    "in_1km": "Tra un chilometro,",
    "alert_speedcam": "Attenzione, autovelox segnalato più avanti.",
    "alert_police": "Attenzione, polizia segnalata più avanti.",
    "alert_accident": "Attenzione, incidente segnalato più avanti.",
    "alert_roadwork": "Attenzione, lavori in corso più avanti.",
    "alert_hazard": "Attenzione, pericolo sulla strada più avanti.",
    "alert_traffic": "Traffico intenso più avanti.",
    "preview": "Ciao, sono la tua guida. Tutto pronto, partiamo! Tra duecento metri, gira a destra.",
}

PACKS: list[dict[str, str]] = [
    {
        "id": "isabella",
        "voice": "it-IT-IsabellaNeural",
        "rate": "-6%",
        "pitch": "-1Hz",
    },
    {
        "id": "elsa",
        "voice": "it-IT-ElsaNeural",
        "rate": "-3%",
        "pitch": "+0Hz",
    },
    {
        "id": "diego",
        "voice": "it-IT-DiegoNeural",
        "rate": "-4%",
        "pitch": "+0Hz",
    },
]

MIN_BYTES = 1024
MAX_ATTEMPTS = 4


def repo_root() -> Path:
    return Path(__file__).resolve().parents[1]


def default_output_dir() -> Path:
    return repo_root() / "ios-native" / "GpsNav" / "Resources" / "VoicePacks"


def is_valid_mp3(path: Path) -> bool:
    if not path.is_file() or path.stat().st_size < MIN_BYTES:
        return False
    header = path.read_bytes()[:3]
    return header == b"ID3" or (len(header) >= 2 and header[0] == 0xFF and (header[1] & 0xE0) == 0xE0)


async def synthesize_clip(text: str, voice: str, rate: str, pitch: str, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = destination.with_suffix(".tmp.mp3")
    last_error: Exception | None = None
    for attempt in range(1, MAX_ATTEMPTS + 1):
        try:
            if tmp_path.exists():
                tmp_path.unlink()
            communicate = edge_tts.Communicate(text, voice, rate=rate, pitch=pitch)
            await communicate.save(str(tmp_path))
            if not is_valid_mp3(tmp_path):
                size = tmp_path.stat().st_size if tmp_path.exists() else 0
                raise RuntimeError(f"invalid audio ({size} bytes)")
            tmp_path.replace(destination)
            return
        except Exception as exc:  # noqa: BLE001
            last_error = exc
            await asyncio.sleep(min(2 * attempt, 6))
    raise RuntimeError(f"failed to generate {destination.name}: {last_error}")


async def generate_pack(pack: dict[str, str], output_dir: Path, semaphore: asyncio.Semaphore, force: bool) -> None:
    pack_dir = output_dir / pack["id"]
    pack_dir.mkdir(parents=True, exist_ok=True)

    async def run_clip(clip_id: str, text: str) -> None:
        destination = pack_dir / f"{clip_id}.mp3"
        if not force and is_valid_mp3(destination):
            print(f"skip {pack['id']}/{clip_id}.mp3")
            return
        async with semaphore:
            print(f"generate {pack['id']}/{clip_id}.mp3")
            await synthesize_clip(text, pack["voice"], pack["rate"], pack["pitch"], destination)

    await asyncio.gather(*(run_clip(clip_id, text) for clip_id, text in CLIPS.items()))


def verify(output_dir: Path) -> None:
    missing: list[str] = []
    for pack in PACKS:
        for clip_id in CLIPS:
            path = output_dir / pack["id"] / f"{clip_id}.mp3"
            if not is_valid_mp3(path):
                missing.append(str(path))
    expected = len(PACKS) * len(CLIPS)
    if missing:
        print("Voice pack verification failed:", file=sys.stderr)
        for item in missing:
            print(f"  {item}", file=sys.stderr)
        raise SystemExit(1)
    print(f"Verified {expected} voice clips in {output_dir}")


async def main_async(args: argparse.Namespace) -> None:
    output_dir = Path(args.output).resolve()
    output_dir.mkdir(parents=True, exist_ok=True)
    semaphore = asyncio.Semaphore(args.concurrency)
    await asyncio.gather(*(generate_pack(pack, output_dir, semaphore, args.force) for pack in PACKS))
    verify(output_dir)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Generate GpsNav neural Italian voice packs")
    parser.add_argument("--output", default=str(default_output_dir()), help="VoicePacks output directory")
    parser.add_argument("--concurrency", type=int, default=6, help="Parallel TTS requests")
    parser.add_argument("--force", action="store_true", help="Regenerate clips even if they already exist")
    parser.add_argument("--verify-only", action="store_true", help="Only verify existing clips")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    if args.verify_only:
        verify(Path(args.output).resolve())
        return
    asyncio.run(main_async(args))


if __name__ == "__main__":
    main()
