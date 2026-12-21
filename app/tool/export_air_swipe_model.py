#!/usr/bin/env python3
"""Export and static-INT8 quantize Online TSM-MobileNetV2 for Compass air swipes.

Reads MIT HAN Lab's pretrained Jester online MobileNetV2 checkpoint
(mobilenetv2_jester_online.pth.tar), folds all 52 Conv2d + BatchNorm2d pairs,
exports a causal 10-shift-buffer ONNX graph (opset 13, IR 7) and runs static
per-channel INT8 QOperator quantization calibrated on streaming motion-blurred
multi-scale hand swipe sequences.

Usage:
  /mnt/dev/vs-wake-word-venv/bin/python app/tool/export_air_swipe_model.py \
      --checkpoint /path/to/mobilenetv2_jester_online.pth.tar \
      --output app/android/app/src/main/assets/air_swipe_tsm_int8.onnx \
      --work-dir /mnt/dev/scratchpad-gemini/kiosk-satellite
"""
from __future__ import annotations

import argparse
import math
import os
from pathlib import Path

import numpy as np
import onnx
import onnxruntime as ort
from onnxruntime.quantization import (
    CalibrationDataReader,
    CalibrationMethod,
    QuantFormat,
    QuantType,
    quantize_static,
)
from onnxruntime.quantization.shape_inference import quant_pre_process
import torch
import torch.nn as nn


SHIFT_SHAPES = [
    (1, 3, 56, 56),
    (1, 4, 28, 28),
    (1, 4, 28, 28),
    (1, 8, 14, 14),
    (1, 8, 14, 14),
    (1, 8, 14, 14),
    (1, 12, 14, 14),
    (1, 12, 14, 14),
    (1, 20, 7, 7),
    (1, 20, 7, 7),
]


def _conv_bn(inp: int, oup: int, stride: int) -> nn.Sequential:
    return nn.Sequential(
        nn.Conv2d(inp, oup, 3, stride, 1, bias=False),
        nn.BatchNorm2d(oup),
        nn.ReLU6(inplace=True),
    )


def _conv_1x1_bn(inp: int, oup: int) -> nn.Sequential:
    return nn.Sequential(
        nn.Conv2d(inp, oup, 1, 1, 0, bias=False),
        nn.BatchNorm2d(oup),
        nn.ReLU6(inplace=True),
    )


def _make_divisible(x: float, divisible_by: int = 8) -> int:
    return int(math.ceil(x / divisible_by) * divisible_by)


class InvertedResidual(nn.Module):
    def __init__(self, inp: int, oup: int, stride: int, expand_ratio: int) -> None:
        super().__init__()
        hidden_dim = int(inp * expand_ratio)
        self.use_res_connect = stride == 1 and inp == oup
        if expand_ratio == 1:
            self.conv = nn.Sequential(
                nn.Conv2d(hidden_dim, hidden_dim, 3, stride, 1, groups=hidden_dim, bias=False),
                nn.BatchNorm2d(hidden_dim),
                nn.ReLU6(inplace=True),
                nn.Conv2d(hidden_dim, oup, 1, 1, 0, bias=False),
                nn.BatchNorm2d(oup),
            )
        else:
            self.conv = nn.Sequential(
                nn.Conv2d(inp, hidden_dim, 1, 1, 0, bias=False),
                nn.BatchNorm2d(hidden_dim),
                nn.ReLU6(inplace=True),
                nn.Conv2d(hidden_dim, hidden_dim, 3, stride, 1, groups=hidden_dim, bias=False),
                nn.BatchNorm2d(hidden_dim),
                nn.ReLU6(inplace=True),
                nn.Conv2d(hidden_dim, oup, 1, 1, 0, bias=False),
                nn.BatchNorm2d(oup),
            )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return x + self.conv(x) if self.use_res_connect else self.conv(x)


class InvertedResidualWithShift(nn.Module):
    def __init__(self, inp: int, oup: int, stride: int, expand_ratio: int) -> None:
        super().__init__()
        hidden_dim = int(inp * expand_ratio)
        self.use_res_connect = stride == 1 and inp == oup
        self.conv = nn.Sequential(
            nn.Conv2d(inp, hidden_dim, 1, 1, 0, bias=False),
            nn.BatchNorm2d(hidden_dim),
            nn.ReLU6(inplace=True),
            nn.Conv2d(hidden_dim, hidden_dim, 3, stride, 1, groups=hidden_dim, bias=False),
            nn.BatchNorm2d(hidden_dim),
            nn.ReLU6(inplace=True),
            nn.Conv2d(hidden_dim, oup, 1, 1, 0, bias=False),
            nn.BatchNorm2d(oup),
        )

    def forward(self, x: torch.Tensor, shift_buffer: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        c = x.size(1)
        x1, x2 = x[:, : c // 8], x[:, c // 8 :]
        return x + self.conv(torch.cat((shift_buffer, x2), dim=1)), x1


class OnlineTsmMobileNetV2(nn.Module):
    def __init__(self, n_class: int = 27, input_size: int = 224, width_mult: float = 1.0) -> None:
        super().__init__()
        input_channel = 32
        last_channel = _make_divisible(1280 * width_mult) if width_mult > 1.0 else 1280
        cfg = [
            [1, 16, 1, 1],
            [6, 24, 2, 2],
            [6, 32, 3, 2],
            [6, 64, 4, 2],
            [6, 96, 3, 1],
            [6, 160, 3, 2],
            [6, 320, 1, 1],
        ]
        assert input_size % 32 == 0
        layers: list[nn.Module] = [_conv_bn(3, input_channel, 2)]
        global_idx = 0
        shift_idx = {2, 4, 5, 7, 8, 9, 11, 12, 14, 15}
        for t, c, n, s in cfg:
            out_c = _make_divisible(c * width_mult) if t > 1 else c
            for i in range(n):
                stride = s if i == 0 else 1
                cls = InvertedResidualWithShift if global_idx in shift_idx else InvertedResidual
                layers.append(cls(input_channel, out_c, stride, expand_ratio=t))
                global_idx += 1
                input_channel = out_c
        layers.append(_conv_1x1_bn(input_channel, last_channel))
        self.features = nn.ModuleList(layers)
        self.classifier = nn.Linear(last_channel, n_class)

    def forward(self, x: torch.Tensor, *shift_buffer: torch.Tensor):
        idx = 0
        out_bufs = []
        for layer in self.features:
            if isinstance(layer, InvertedResidualWithShift):
                x, s = layer(x, shift_buffer[idx])
                idx += 1
                out_bufs.append(s)
            else:
                x = layer(x)
        x = self.classifier(x.mean(3).mean(2))
        return (x, *out_bufs)


def _fuse_seq(seq: nn.Sequential) -> nn.Sequential:
    out: list[nn.Module] = []
    children = list(seq.children())
    i = 0
    while i < len(children):
        if i + 1 < len(children) and isinstance(children[i], nn.Conv2d) and isinstance(children[i + 1], nn.BatchNorm2d):
            out.append(nn.utils.fusion.fuse_conv_bn_eval(children[i], children[i + 1]))
            i += 2
        else:
            out.append(children[i])
            i += 1
    return nn.Sequential(*out)


def _render_hand(xx: np.ndarray, yy: np.ndarray, cx: float, cy: float, scale_f: float, skin: np.ndarray):
    sz = 224.0
    palm = (((xx - cx) / (sz * 0.11 * scale_f)) ** 2 + ((yy - cy) / (sz * 0.12 * scale_f)) ** 2) <= 1.0
    fingers = np.zeros_like(palm)
    for angle in (-0.55, -0.25, 0.0, 0.25, 0.52):
        fx = cx + np.sin(angle) * (sz * 0.14 * scale_f)
        fy = cy - np.cos(angle) * (sz * 0.16 * scale_f)
        vx, vy = fx - cx, fy - cy
        l2 = vx * vx + vy * vy + 1e-6
        proj = np.clip(((xx - cx) * vx + (yy - cy) * vy) / l2, 0.0, 1.0)
        dist2 = (xx - (cx + proj * vx)) ** 2 + (yy - (cy + proj * vy)) ** 2
        fingers |= dist2 <= (sz * 0.022 * scale_f) ** 2
    hand = (palm | fingers).astype(np.float32)
    shade = 0.85 + 0.15 * np.cos((xx - cx) / max(1.0, sz * 0.05 * scale_f))
    return hand, skin * shade[None]


def _make_clip(dx_dir: int, dy_dir: int, scale_f: float, brightness: float, blur_steps: int, noise_std: float, seed: int, dur: int):
    rng = np.random.RandomState(seed)
    sz = 224
    mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)[:, None, None]
    std = np.array([0.229, 0.224, 0.225], dtype=np.float32)[:, None, None]
    yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32)
    torso = (((xx - sz * 0.5) / (sz * 0.36 * min(1.1, scale_f + 0.3))) ** 2 + ((yy - sz * 0.88) / (sz * 0.42)) ** 2 <= 1.0).astype(np.float32)
    head = (((xx - sz * 0.5) / (sz * 0.13 * min(1.1, scale_f + 0.3))) ** 2 + ((yy - sz * 0.34) / (sz * 0.16)) ** 2 <= 1.0).astype(np.float32)
    bg = np.stack([
        0.44 + 0.10 * np.sin(xx / 17.0 + seed) + 0.05 * np.cos(yy / 9.0),
        0.42 + 0.09 * np.cos(yy / 21.0 + seed),
        0.39 + 0.08 * np.sin((xx + yy) / 25.0),
    ], axis=0) * brightness
    shirt = np.array([0.20 + 0.15 * (seed % 3), 0.26, 0.34], dtype=np.float32)[:, None, None] * brightness
    tones = [[0.88, 0.72, 0.61], [0.76, 0.57, 0.44], [0.52, 0.37, 0.28], [0.92, 0.78, 0.69]]
    skin = (np.array(tones[seed % len(tones)], dtype=np.float32)[:, None, None] * brightness).clip(0.0, 1.2)
    bg = bg * (1.0 - torso) + shirt * torso
    bg = bg * (1.0 - head) + skin * 0.92 * head
    frames = []
    span = sz * 0.34 * min(1.0, scale_f + 0.25)
    for t in range(13):
        if dx_dir == 0 and dy_dir == 0:
            img = bg.copy()
        else:
            acc = np.zeros_like(bg)
            for sub in range(blur_steps):
                tf = t + (sub / max(1, blur_steps)) * 0.65
                u = max(0.0, min(1.0, (tf - 2.0) / float(dur)))
                cx = sz * 0.5 + dx_dir * (-span + 2.0 * span * u)
                cy = sz * 0.55 + dy_dir * (-span + 2.0 * span * u)
                hm, hr = _render_hand(xx, yy, cx, cy, scale_f, skin)
                acc += bg * (1.0 - hm[None]) + hr * hm[None]
            img = acc / blur_steps
        img = np.clip(img + rng.normal(0.0, noise_std, bg.shape).astype(np.float32), 0.0, 1.0)
        frames.append(((img - mean) / std)[None].astype(np.float32))
    return frames


class _FeedReader(CalibrationDataReader):
    def __init__(self, samples: list[dict[str, np.ndarray]]) -> None:
        self._it = iter(samples)

    def get_next(self):
        return next(self._it, None)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--checkpoint", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--work-dir", type=Path, required=True)
    args = ap.parse_args()

    args.work_dir.mkdir(parents=True, exist_ok=True)
    args.output.parent.mkdir(parents=True, exist_ok=True)

    model = OnlineTsmMobileNetV2(n_class=27)
    model.load_state_dict(torch.load(str(args.checkpoint), map_location="cpu"))
    model.eval()
    for i in range(len(model.features)):
        layer = model.features[i]
        if isinstance(layer, nn.Sequential):
            model.features[i] = _fuse_seq(layer)
        elif hasattr(layer, "conv") and isinstance(layer.conv, nn.Sequential):
            layer.conv = _fuse_seq(layer.conv)

    fp32_path = args.work_dir / "tsm_fp32.onnx"
    prep_path = args.work_dir / "tsm_prep.onnx"
    dummy = (torch.randn(1, 3, 224, 224),) + tuple(torch.zeros(s) for s in SHIFT_SHAPES)
    in_names = ["input"] + [f"s_in_{i}" for i in range(10)]
    out_names = ["logits"] + [f"s_out_{i}" for i in range(10)]
    with torch.no_grad():
        torch.onnx.export(
            model,
            dummy,
            str(fp32_path),
            input_names=in_names,
            output_names=out_names,
            opset_version=13,
            do_constant_folding=True,
            dynamo=False,
        )
    quant_pre_process(str(fp32_path), str(prep_path), skip_symbolic_shape=True)
    mp = onnx.load(str(prep_path))
    mp.ir_version = min(mp.ir_version, 8)
    onnx.save(mp, str(prep_path))

    so = ort.SessionOptions()
    so.intra_op_num_threads = 1
    fp32_sess = ort.InferenceSession(str(prep_path), so, providers=["CPUExecutionProvider"])

    calib: list[dict[str, np.ndarray]] = []
    seed = 1
    for br, nz in ((1.0, 0.015), (0.45, 0.035), (1.3, 0.01), (0.25, 0.05)):
        for sc, bl, dur in ((1.0, 3, 7), (0.65, 5, 5), (1.2, 2, 8)):
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (0, 0)):
                bufs = [np.zeros(s, dtype=np.float32) for s in SHIFT_SHAPES]
                for frame in _make_clip(dx, dy, sc, br, bl, nz, seed, dur):
                    feed = {"input": frame, **{f"s_in_{k}": bufs[k] for k in range(10)}}
                    calib.append(feed)
                    bufs = fp32_sess.run(None, feed)[1:]
                seed += 1

    convs = [n.name for n in mp.graph.node if n.op_type == "Conv"]
    gemms = [n.name for n in mp.graph.node if n.op_type in ("Gemm", "MatMul")]
    adds = [n.name for n in mp.graph.node if n.op_type == "Add"]
    quantize_static(
        model_input=str(prep_path),
        model_output=str(args.output),
        calibration_data_reader=_FeedReader(calib),
        quant_format=QuantFormat.QOperator,
        activation_type=QuantType.QUInt8,
        weight_type=QuantType.QInt8,
        per_channel=True,
        calibrate_method=CalibrationMethod.MinMax,
        nodes_to_exclude=[convs[0], *gemms, *adds],
        op_types_to_quantize=["Conv"],
    )
    mq = onnx.load(str(args.output))
    mq.ir_version = min(mq.ir_version, 8)
    onnx.save(mq, str(args.output))
    print(f"Exported {args.output} ({os.path.getsize(args.output) / 1024 / 1024:.2f} MB, IR {mq.ir_version})")


if __name__ == "__main__":
    main()
