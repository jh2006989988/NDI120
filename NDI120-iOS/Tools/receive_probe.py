#!/usr/bin/env python3
"""NDI receiver throughput probe. Python 3.10+, standard library + official NDI runtime.

Measure real decoded arrivals, source PTS and per-submission sequence metadata.
The NDI advertised frame_rate_N is recorded but is never used as measured FPS.
"""
from __future__ import annotations
import argparse
import csv
import ctypes as C
import ctypes.util
import json
import os
from pathlib import Path
import sys
import time
import xml.etree.ElementTree as ET

class Source(C.Structure):
    _fields_ = [("name", C.c_char_p), ("url", C.c_char_p)]

class ReceiveSettings(C.Structure):
    _fields_ = [("source", Source), ("color_format", C.c_int),
                ("bandwidth", C.c_int), ("allow_video_fields", C.c_bool),
                ("receiver_name", C.c_char_p)]

class VideoFrame(C.Structure):
    _fields_ = [("width", C.c_int), ("height", C.c_int), ("fourcc", C.c_uint32),
                ("rate_n", C.c_int), ("rate_d", C.c_int), ("aspect", C.c_float),
                ("format", C.c_int), ("timecode", C.c_int64), ("data", C.c_void_p),
                ("stride", C.c_int), ("metadata", C.c_char_p), ("timestamp", C.c_int64)]

def load_runtime(explicit: str | None):
    candidates = []
    if explicit:
        candidates.append(explicit)
    else:
        for key in ("NDI_RUNTIME_DIR_V6", "NDI_RUNTIME_DIR_V5"):
            if os.environ.get(key):
                candidates.append(str(Path(os.environ[key]) / "Processing.NDI.Lib.x64.dll"))
        program_files = Path(os.environ.get("ProgramFiles", "C:/Program Files"))
        for product in ("NDI 6 Tools", "NDI 5 Tools"):
            candidates.append(str(program_files / "NDI" / product / "Runtime" / "Processing.NDI.Lib.x64.dll"))
        if sys.platform == "darwin":
            candidates += ["/usr/local/lib/libndi.dylib", "/Library/NDI SDK for Apple/lib/macOS/libndi.dylib"]
        resolved = ctypes.util.find_library("ndi")
        if resolved:
            candidates.append(resolved)
    errors = []
    dll_directory = None
    for candidate in candidates:
        try:
            if sys.platform == "win32" and Path(candidate).is_file():
                dll_directory = os.add_dll_directory(str(Path(candidate).resolve().parent))
            runtime = C.CDLL(candidate)
            runtime._dll_directory_handle = dll_directory
            return runtime
        except OSError as exc:
            errors.append(f"{candidate}: {exc}")
    raise RuntimeError("没有加载到 64 位官方 NDI Runtime。使用 --dll 指定 SDK/Runtime 中的动态库。\n" + "\n".join(errors))

def bind(lib):
    definitions = {
        "NDIlib_initialize": ([], C.c_bool),
        "NDIlib_destroy": ([], None),
        "NDIlib_find_create_v2": ([C.c_void_p], C.c_void_p),
        "NDIlib_find_destroy": ([C.c_void_p], None),
        "NDIlib_find_wait_for_sources": ([C.c_void_p, C.c_uint32], C.c_bool),
        "NDIlib_find_get_current_sources": ([C.c_void_p, C.POINTER(C.c_uint32)], C.POINTER(Source)),
        "NDIlib_recv_create_v3": ([C.POINTER(ReceiveSettings)], C.c_void_p),
        "NDIlib_recv_destroy": ([C.c_void_p], None),
        "NDIlib_recv_capture_v2": ([C.c_void_p, C.POINTER(VideoFrame), C.c_void_p, C.c_void_p, C.c_uint32], C.c_int),
        "NDIlib_recv_free_video_v2": ([C.c_void_p, C.POINTER(VideoFrame)], None),
    }
    for name, (arguments, result) in definitions.items():
        function = getattr(lib, name)
        function.argtypes = arguments
        function.restype = result

def discover(lib, requested: str, timeout: float) -> tuple[bytes, bytes | None]:
    finder = lib.NDIlib_find_create_v2(None)
    if not finder:
        raise RuntimeError("NDI 源发现器创建失败。")
    names = []
    try:
        until = time.monotonic() + timeout
        while time.monotonic() < until:
            count = C.c_uint32()
            sources = lib.NDIlib_find_get_current_sources(finder, C.byref(count))
            candidates = []
            names = []
            for i in range(count.value):
                item = sources[i]
                name = bytes(item.name or b"")
                url = bytes(item.url) if item.url else None
                decoded = name.decode("utf-8", errors="replace")
                names.append(decoded)
                if requested.casefold() in decoded.casefold():
                    candidates.append((name, url))
            if len(candidates) == 1:
                return candidates[0]
            if len(candidates) > 1:
                raise RuntimeError("匹配多个源，请用 --source 填写更完整的名称：" + "，".join(names))
            lib.NDIlib_find_wait_for_sources(finder, 500)
        raise RuntimeError("发现源超时。已发现：" + ("，".join(names) or "无") + "。检查源名称、同一网段和本地网络权限。")
    finally:
        lib.NDIlib_find_destroy(finder)

def read_metadata(raw: bytes | None) -> int | None:
    if not raw:
        return None
    try:
        xml = ET.fromstring(raw.decode("utf-8"))
        marker = xml if xml.tag == "ndi120" else xml.find(".//ndi120")
        return int(marker.attrib["sequence"]) if marker is not None else None
    except (ET.ParseError, UnicodeError, ValueError, KeyError):
        return None

def summarize(rows: list[dict], *, duration: float, target: float, minimum_ratio: float = .95) -> dict:
    if not rows:
        return {"result": "FAIL", "reason": "没有收到视频帧", "received_fps": 0.0, "frames": 0}
    # Duration is the entire measurement window, including stalls and final silence.
    # Counting only first-to-last frames would conceal a stream that stopped early.
    receive_fps = len(rows) / max(duration, .001)
    pts = [int(row["pts100ns"]) for row in rows]
    span = (pts[-1] - pts[0]) / 10_000_000 if len(pts) > 1 else 0
    unique_pts = len(set(pts))
    source_fps = (unique_pts - 1) / span if span > 0 else 0
    sequences = [int(r["sequence"]) for r in rows if r["sequence"] != ""]
    gaps = sum(max(0, b - a - 1) for a, b in zip(sequences, sequences[1:]))
    repeated = len(sequences) - len(set(sequences))
    resets = sum(b < a for a, b in zip(sequences, sequences[1:]))
    second_bins: dict[int, int] = {}
    for row in rows:
        bucket = int(float(row["elapsed_s"]))
        second_bins[bucket] = second_bins.get(bucket, 0) + 1
    full_seconds = max(0, int(duration))
    bins = [second_bins.get(i, 0) for i in range(full_seconds)]
    minimum = target * minimum_ratio
    metadata_complete = len(sequences) == len(rows)
    result = (receive_fps >= minimum and source_fps >= minimum and unique_pts == len(pts)
              and metadata_complete and repeated == 0 and resets == 0)
    return {
        "result": "PASS" if result else "FAIL",
        "measurement_seconds": round(duration, 3), "frames": len(rows),
        "received_fps": round(receive_fps, 3), "source_pts_fps": round(source_fps, 3),
        "target_fps": target, "pass_minimum_fps": minimum,
        "min_full_second_frames": min(bins) if bins else None,
        "unique_pts": unique_pts, "metadata_frames": len(sequences),
        "submission_sequence_gaps": gaps, "duplicate_sequences": repeated,
        "sequence_resets": resets,
        "note": "PASS 表示平均实收和源时间戳帧率达到目标的 95%，且每帧具有独立 PTS 与提交序号。帧序号证明提交次数；动态测试图用于核对画面内容。",
    }

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", default="NDI120")
    parser.add_argument("--seconds", type=float, default=60)
    parser.add_argument("--warmup", type=float, default=5)
    parser.add_argument("--discovery-timeout", type=float, default=15)
    parser.add_argument("--target", type=float, default=120)
    parser.add_argument("--dll")
    parser.add_argument("--output", type=Path, default=Path("receive.csv"))
    args = parser.parse_args()
    if C.sizeof(C.c_void_p) != 8:
        parser.error("请运行 64 位 Python。")
    if args.seconds <= 0 or args.warmup < 0 or args.target <= 0:
        parser.error("seconds 与 target 需大于零，warmup 需非负。")
    if args.output.exists() or args.output.with_suffix(".json").exists():
        parser.error("输出已存在；请换一个 --output 文件名，保留之前的实测记录。")
    lib = load_runtime(args.dll)
    bind(lib)
    if not lib.NDIlib_initialize():
        raise RuntimeError("NDI Runtime 初始化失败。")
    receiver = None
    rows = []
    measurement_start = None
    try:
        name, url = discover(lib, args.source, args.discovery_timeout)
        print("接收源：", name.decode("utf-8", errors="replace"), flush=True)
        # color_format=0 BGRX/BGRA, bandwidth=100 highest, progressive frames.
        settings = ReceiveSettings(Source(name, url), 0, 100, False, b"NDI120 Throughput Probe")
        receiver = lib.NDIlib_recv_create_v3(C.byref(settings))
        if not receiver:
            raise RuntimeError("NDI 接收器创建失败。")
        warmup_until = time.monotonic() + args.warmup
        while True:
            now = time.monotonic()
            if measurement_start is None and now >= warmup_until:
                measurement_start = now
                print(f"开始 {args.seconds:g} 秒实收检测……", flush=True)
            if measurement_start is not None and now - measurement_start >= args.seconds:
                break
            video = VideoFrame()
            kind = lib.NDIlib_recv_capture_v2(receiver, C.byref(video), None, None, 100)
            if kind == 4:
                raise RuntimeError("NDI 接收器报告连接错误。")
            if kind != 1:
                continue
            try:
                arrived = time.monotonic()
                if measurement_start is None or arrived - measurement_start >= args.seconds:
                    continue
                sequence = read_metadata(video.metadata)
                rows.append({
                    "elapsed_s": round(arrived - measurement_start, 7),
                    "pts100ns": video.timecode,
                    "sequence": sequence if sequence is not None else "",
                    "width": video.width, "height": video.height,
                    "advertised_rate_n": video.rate_n, "advertised_rate_d": video.rate_d,
                })
            finally:
                lib.NDIlib_recv_free_video_v2(receiver, C.byref(video))
    finally:
        if receiver:
            lib.NDIlib_recv_destroy(receiver)
        lib.NDIlib_destroy()
    report = summarize(rows, duration=args.seconds, target=args.target)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    fields = ["elapsed_s", "pts100ns", "sequence", "width", "height", "advertised_rate_n", "advertised_rate_d"]
    with args.output.open("w", newline="", encoding="utf-8-sig") as file:
        writer = csv.DictWriter(file, fields)
        writer.writeheader()
        writer.writerows(rows)
    args.output.with_suffix(".json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report["result"] == "PASS" else 2

if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (RuntimeError, OSError, AttributeError) as error:
        print("检测失败：" + str(error), file=sys.stderr)
        raise SystemExit(1)
