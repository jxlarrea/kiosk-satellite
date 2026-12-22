#!/usr/bin/env python3
"""Export and static-UINT8 QDQ quantize Online TSM-MobileNetV2 for Compass air swipes.

Reads MIT HAN Lab's pretrained Jester online MobileNetV2 checkpoint
(mobilenetv2_jester_online.pth.tar), folds all 52 Conv2d + BatchNorm2d pairs,
replaces dual ReduceMean with AdaptiveAvgPool2d(1) so XNNPACK fuses global
pooling, runs static QDQ UINT8 quantization calibrated on streaming
motion-blurred multi-scale hand swipe sequences and eliminates boundary and
TSM Slice float round-trips:

- Input 'input' accepts quantized NHWC uint8 [1, in_hw, in_hw, 3] directly.
- All 20 TSM Slice ops slice quantized uint8 activations directly.
- All 10 causal shift buffers (s_in_0..9 / s_out_0..9) pass quantized uint8
  tensors [1, C, sK, sK] directly across frames with zero Q/DQ copies.
- Symbolic spatial dimensions (in_hw, s4, s8, s16, s32) let a single 2.3 MB
  ONNX asset run with static XNNPACK shapes at 224x224 on 64-bit devices and
  192x192 on 32-bit ARMv7 devices via AddFreeDimensionOverrideByName.

Usage:
  /mnt/dev/vs-wake-word-venv/bin/python app/tool/export_air_swipe_model.py \
      --checkpoint /path/to/mobilenetv2_jester_online.pth.tar \
      --output app/android/app/src/main/assets/air_swipe_tsm_int8.onnx \
      --work-dir /mnt/dev/scratchpad-gemini/kiosk-satellite
"""
from __future__ import annotations

import argparse
from collections import Counter
import math
import os
from pathlib import Path

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper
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


SHIFT_CHANNELS = [3, 4, 4, 8, 8, 8, 12, 12, 20, 20]
SHIFT_STRIDES = [4, 8, 8, 16, 16, 16, 16, 16, 32, 32]


def shift_shapes_for(sz: int) -> list[tuple[int, int, int, int]]:
    return [
        (1, c, sz // st, sz // st)
        for c, st in zip(SHIFT_CHANNELS, SHIFT_STRIDES)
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
        self.pool = nn.AdaptiveAvgPool2d((1, 1))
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
        x = self.classifier(self.pool(x).flatten(1))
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


def _make_clip(sz: int, dx_dir: int, dy_dir: int, scale_f: float, brightness: float, seed: int):
    rng = np.random.RandomState(seed)
    mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)[:, None, None]
    std = np.array([0.229, 0.224, 0.225], dtype=np.float32)[:, None, None]
    yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32) * (224.0 / float(sz))
    bg = np.stack([
        0.44 + 0.10 * np.sin(xx / 17.0 + seed),
        0.42 + 0.09 * np.cos(yy / 21.0 + seed),
        0.39 + 0.08 * np.sin((xx + yy) / 25.0),
    ], axis=0) * brightness
    skin = (np.array([0.85, 0.68, 0.56], dtype=np.float32)[:, None, None] * brightness).clip(0.0, 1.2)
    frames = []
    span = 224.0 * 0.34
    for t in range(9):
        if dx_dir == 0 and dy_dir == 0:
            img = bg.copy()
        else:
            u = max(0.0, min(1.0, (t - 1.5) / 5.0))
            cx = 112.0 + dx_dir * (-span + 2.0 * span * u)
            cy = 120.0 + dy_dir * (-span + 2.0 * span * u)
            hm, hr = _render_hand(xx, yy, cx, cy, scale_f, skin)
            img = bg * (1.0 - hm[None]) + hr * hm[None]
        img = np.clip(img + rng.normal(0.0, 0.02, bg.shape).astype(np.float32), 0.0, 1.0)
        frames.append(((img - mean) / std)[None].astype(np.float32))
    return frames


class _FeedReader(CalibrationDataReader):
    def __init__(self, samples: list[dict[str, np.ndarray]]) -> None:
        self._it = iter(samples)

    def get_next(self):
        return next(self._it, None)


def _apply_u8io_surgery(qdq_path: Path, out_path: Path) -> None:
    """Rewrites boundary input/shifts and TSM Slice chains to direct uint8 I/O."""
    m = onnx.load(str(qdq_path))
    g = m.graph

    init_map = {init.name: numpy_helper.to_array(init) for init in g.initializer}
    prod_of = {o: n for n in g.node for o in n.output}
    consumers_of: dict[str, list[onnx.NodeProto]] = {}
    for n in g.node:
        for inp in n.input:
            consumers_of.setdefault(inp, []).append(n)

    in_scale = float(init_map["input_scale"])
    in_zp = int(init_map["input_zero_point"])

    nodes_to_remove = {id(prod_of["input_QuantizeLinear_Output"])}
    new_nodes = [
        helper.make_node(
            "Transpose",
            inputs=["input"],
            outputs=["input_QuantizeLinear_Output"],
            perm=[0, 3, 1, 2],
            name="input_nhwc_to_nchw_u8",
        )
    ]

    for vi in g.input:
        if vi.name == "input":
            vi.type.tensor_type.elem_type = TensorProto.UINT8
            dims = vi.type.tensor_type.shape.dim
            dims[0].Clear()
            dims[0].dim_value = 1
            dims[1].Clear()
            dims[1].dim_param = "in_hw"
            dims[2].Clear()
            dims[2].dim_param = "in_hw"
            dims[3].Clear()
            dims[3].dim_value = 3

    shift_zps = [0] * 10
    shift_scales = [0.0] * 10
    for n in list(g.node):
        if n.op_type != "Slice":
            continue
        dq_node = prod_of[n.input[0]]
        u8_src = dq_node.input[0]
        src_scale_name = dq_node.input[1]
        src_zp_name = dq_node.input[2]
        q_after = consumers_of[n.output[0]][0]
        q_out_name = q_after.output[0]
        nodes_to_remove.add(id(q_after))

        q_cons = consumers_of.get(q_out_name, [])
        if (
            len(q_cons) == 1
            and q_cons[0].op_type == "DequantizeLinear"
            and q_cons[0].output[0].startswith("s_out_")
        ):
            dq_out = q_cons[0]
            s_out_name = dq_out.output[0]
            k_idx = int(s_out_name.split("_")[-1])
            shift_scales[k_idx] = float(init_map[src_scale_name])
            shift_zps[k_idx] = int(init_map[src_zp_name])
            nodes_to_remove.add(id(dq_out))
            n.input[0] = u8_src
            n.output[0] = s_out_name
        else:
            n.input[0] = u8_src
            n.output[0] = q_out_name

    for k in range(10):
        s_in_name = f"s_in_{k}"
        s_out_name = f"s_out_{k}"
        dim_sym = f"s{SHIFT_STRIDES[k]}"
        nodes_to_remove.add(id(prod_of[f"{s_in_name}_QuantizeLinear_Output"]))
        prod_of[f"{s_in_name}_DequantizeLinear_Output"].input[0] = s_in_name
        for init in g.initializer:
            if init.name == f"{s_in_name}_scale":
                init.CopyFrom(numpy_helper.from_array(np.array(shift_scales[k], dtype=np.float32), name=init.name))
            elif init.name == f"{s_in_name}_zero_point":
                init.CopyFrom(numpy_helper.from_array(np.array(shift_zps[k], dtype=np.uint8), name=init.name))
        for vi in g.input:
            if vi.name == s_in_name:
                vi.type.tensor_type.elem_type = TensorProto.UINT8
                dims = vi.type.tensor_type.shape.dim
                dims[0].Clear()
                dims[0].dim_value = 1
                dims[1].Clear()
                dims[1].dim_value = SHIFT_CHANNELS[k]
                dims[2].Clear()
                dims[2].dim_param = dim_sym
                dims[3].Clear()
                dims[3].dim_param = dim_sym
        for vo in g.output:
            if vo.name == s_out_name:
                vo.type.tensor_type.elem_type = TensorProto.UINT8
                dims = vo.type.tensor_type.shape.dim
                dims[0].Clear()
                dims[0].dim_value = 1
                dims[1].Clear()
                dims[1].dim_value = SHIFT_CHANNELS[k]
                dims[2].Clear()
                dims[2].dim_param = dim_sym
                dims[3].Clear()
                dims[3].dim_param = dim_sym

    del g.value_info[:]
    all_nodes = new_nodes + [n for n in g.node if id(n) not in nodes_to_remove]
    changed = True
    while changed:
        changed = False
        used = {vo.name for vo in g.output} | {inp for n in all_nodes for inp in n.input}
        kept = []
        for n in all_nodes:
            if all(o not in used for o in n.output):
                changed = True
            else:
                kept.append(n)
        all_nodes = kept

    # Also prune unused initializers cleanly so ORT logs zero cleanup warnings at load
    used_inputs = {inp for n in all_nodes for inp in n.input}
    kept_inits = [init for init in g.initializer if init.name in used_inputs]
    del g.initializer[:]
    g.initializer.extend(kept_inits)

    del g.node[:]
    g.node.extend(all_nodes)
    m.ir_version = min(m.ir_version, 8)

    del m.metadata_props[:]
    for key, val in (
        ("input_scale", f"{in_scale:.10g}"),
        ("input_zero_point", str(in_zp)),
        ("shift_zero_points", ",".join(str(z) for z in shift_zps)),
    ):
        prop = m.metadata_props.add()
        prop.key = key
        prop.value = val

    onnx.save(m, str(out_path))
    c = Counter(n.op_type for n in m.graph.node)
    print(
        f"Exported {out_path} ({os.path.getsize(out_path) / 1024 / 1024:.2f} MB, IR {m.ir_version})\n"
        f"  input_scale={in_scale:.8f}, input_zero_point={in_zp}, shift_zero_points={shift_zps}\n"
        f"  Q={c['QuantizeLinear']}, DQ={c['DequantizeLinear']}, Slice={c['Slice']}, Conv={c['Conv']}"
    )


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--checkpoint", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--work-dir", type=Path, required=True)
    args = ap.parse_args()

    args.work_dir.mkdir(parents=True, exist_ok=True)
    args.output.parent.mkdir(parents=True, exist_ok=True)

    calib_sz = 192
    model = OnlineTsmMobileNetV2(n_class=27, input_size=calib_sz)
    model.load_state_dict(torch.load(str(args.checkpoint), map_location="cpu"))
    model.eval()
    for i in range(len(model.features)):
        layer = model.features[i]
        if isinstance(layer, nn.Sequential):
            model.features[i] = _fuse_seq(layer)
        elif hasattr(layer, "conv") and isinstance(layer.conv, nn.Sequential):
            layer.conv = _fuse_seq(layer.conv)

    shapes = shift_shapes_for(calib_sz)
    fp32_path = args.work_dir / "tsm_fp32.onnx"
    prep_path = args.work_dir / "tsm_prep.onnx"
    qdq_path = args.work_dir / "tsm_qdq_raw.onnx"
    dummy = (torch.randn(1, 3, calib_sz, calib_sz),) + tuple(torch.zeros(s) for s in shapes)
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
    so.intra_op_num_threads = 2
    fp32_sess = ort.InferenceSession(str(prep_path), so, providers=["CPUExecutionProvider"])

    calib: list[dict[str, np.ndarray]] = []
    seed = 1
    for br in (1.0, 0.45):
        for sc in (1.0, 0.65):
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (0, 0)):
                bufs = [np.zeros(s, dtype=np.float32) for s in shapes]
                for frame in _make_clip(calib_sz, dx, dy, sc, br, seed):
                    feed = {"input": frame, **{f"s_in_{k}": bufs[k] for k in range(10)}}
                    calib.append(feed)
                    bufs = fp32_sess.run(None, feed)[1:]
                seed += 1

    quantize_static(
        model_input=str(prep_path),
        model_output=str(qdq_path),
        calibration_data_reader=_FeedReader(calib),
        quant_format=QuantFormat.QDQ,
        activation_type=QuantType.QUInt8,
        weight_type=QuantType.QUInt8,
        per_channel=False,
        calibrate_method=CalibrationMethod.MinMax,
        op_types_to_quantize=["Conv", "Clip", "Concat", "Slice", "GlobalAveragePool", "Flatten", "Gemm", "Add"],
    )
    _apply_u8io_surgery(qdq_path, args.output)


if __name__ == "__main__":
    main()
