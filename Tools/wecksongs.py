"""Encode a complete YuE2 take for the app, plus full and short AlarmKit WAVs.

Usage: python3 Tools/wecksongs.py apricotSky original.wav --start 12 --length 26
Requires FFmpeg with ffprobe. The input file is only read.
"""
from argparse import ArgumentParser
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

SONGS = {
    "apricotSky": "Aprikosenhimmel",
    "openWindow": "Fenster auf",
    "outOfBed": "Raus aus den Federn",
}
SOUNDS = Path(__file__).resolve().parents[1] / "Verschlafen" / "Sounds"


def inspect(path):
    info = subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
        "stream=codec_name,channels,sample_rate,duration", "-of", "json", str(path),
    ])
    return json.loads(info)["streams"][0]


def render(source, chain, *output):
    result = subprocess.run([
        "ffmpeg", "-hide_banner", "-nostats", "-nostdin", "-xerror", "-i", str(source),
        "-map", "0:a:0", "-map_metadata", "-1", "-af", chain, *output,
    ], check=True, stderr=subprocess.PIPE, text=True)
    return result.stderr


def normalize(source, filters, target):
    # Two passes keep an already balanced performance at a constant gain.
    # FFmpeg only switches to variable gain if a linear pass would exceed the limits.
    meter = f"loudnorm=I={target}:LRA=18:TP=-1.8"
    report = render(source, f"{filters},{meter}:print_format=json", "-f", "null", "-")
    data = json.loads(report[report.rindex("{"):report.rindex("}") + 1])
    if not -55 < float(data["input_i"]) < 0:
        raise ValueError(f"Unexpected source loudness: {data['input_i']} LUFS")
    settings = ":".join(f"measured_{key}={data['input_' + key]}" for key in ("i", "tp", "lra", "thresh"))
    return f"{filters},{meter}:{settings}:offset={data['target_offset']}:linear=true,aresample=44100"


def verify(path, expected):
    info = inspect(path)
    length = float(info["duration"])
    if abs(length - expected) > 0.1:
        raise ValueError(f"{path.name} changed duration to {length:.3f}s")
    if path.suffix == ".wav":
        if info["codec_name"] != "pcm_s16le" or info["channels"] != 1 or info["sample_rate"] != "44100":
            raise ValueError("Expected a mono 16-bit PCM alarm at 44.1 kHz")
    stats = render(path, "ebur128=peak=true:framelog=verbose,silencedetect=n=-48dB:d=1.5",
                   "-f", "null", "-")
    loudness = float(re.search(r"\bI:\s+([\d.-]+) LUFS", stats)[1])
    peak = float(re.search(r"Peak:\s+([\d.-]+) dBFS", stats)[1])
    if path.suffix == ".wav" and (peak >= 0 or not -21 < loudness < -12):
        raise ValueError(f"Check mastering for {path.name}: {peak} dBTP, {loudness} LUFS")
    pauses = [float(pause) for pause in re.findall(r"silence_duration: ([\d.]+)", stats)]
    if path.suffix == ".wav" and pauses:
        raise ValueError(f"{path.name} has an extended silent passage: {max(pauses):.1f}s")
    print(f"{path.name}  {length:.2f}s  {loudness:.1f} LUFS  peak {peak:.1f} dBTP  pauses {pauses}")


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("song", choices=SONGS)
    parser.add_argument("source", type=Path)
    parser.add_argument("--start", type=float, required=True, help="Start of the selected hook, in seconds")
    parser.add_argument("--length", type=float, default=26)
    parser.add_argument("--out", type=Path, default=SOUNDS)
    args = parser.parse_args()
    source = args.source.resolve()
    seconds = float(inspect(source)["duration"])
    if args.start < 0 or not 4 <= args.length < 30 or args.start + args.length > seconds:
        parser.error("Choose an excerpt of 4 to less than 30 seconds within the source")
    args.out.mkdir(exist_ok=True, parents=True)
    if source in [(args.out / (args.song + ext)).resolve() for ext in (".m4a", ".wav", "-full.wav")]:
        parser.error("Input and output must use different paths")

    with TemporaryDirectory(dir=args.out) as temp:
        full = Path(temp) / (args.song + ".m4a")
        locked = Path(temp) / (args.song + "-full.wav")
        clip = Path(temp) / (args.song + ".wav")
        # Both full-length versions start from the original recording. Only
        # the optional excerpt gets new fades and a separate loudness pass.
        render(source, "anull",
               "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart",
               "-metadata", f"title={SONGS[args.song]}", "-metadata", "album=Verschlafen",
               "-metadata", "comment=Musik mit YuE2 erstellt", str(full))
        render(source, "aformat=channel_layouts=mono,aresample=44100", "-c:a", "pcm_s16le", str(locked))
        excerpt = (f"atrim=start={args.start}:duration={args.length},asetpts=PTS-STARTPTS,"
                   f"aformat=channel_layouts=mono,afade=in:d=0.025,"
                   f"afade=out:st={args.length - 0.32:.4f}:d=0.32")
        render(source, normalize(source, excerpt, -15), "-c:a", "pcm_s16le", str(clip))
        verify(full, seconds)
        verify(locked, seconds)
        verify(clip, args.length)
        for file in (full, locked, clip):
            file.replace(args.out / file.name)


if __name__ == "__main__":
    main()
