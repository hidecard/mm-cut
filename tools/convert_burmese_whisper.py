#!/usr/bin/env python3
"""Convert a Hugging Face Whisper safetensors checkpoint to whisper.cpp ggml.

Adapted from whisper.cpp convert-h5-to-ggml.py (MIT): torch/transformers
replaced with safetensors + numpy only, so CI needs no torch install.

Used by .github/workflows/models.yml to build the Burmese fine-tune model
(thantzinphyo/Whisper-Small-ASR, Apache-2.0; base model OpenAI Whisper, MIT)
hosted on the models-v1 release. The conversion is deterministic for a given
checkpoint: tensor order comes from the safetensors file and float16
conversion is IEEE round-to-nearest, so the output SHA-256 is reproducible
and pinned in the model catalog.

Usage:
    convert_burmese_whisper.py --model-dir DIR --output FILE

DIR must contain config.json, model.safetensors, vocab.json and
mel_filters.npz (from openai/whisper-small and openai/whisper respectively;
the fine-tune keeps the stock Whisper vocab and mel filters).
"""

import argparse
import json
import struct
import sys
from pathlib import Path

import numpy as np
from safetensors import safe_open

CONV_MAP = {
    'self_attn.k_proj': 'attn.key', 'self_attn.q_proj': 'attn.query',
    'self_attn.v_proj': 'attn.value', 'self_attn.out_proj': 'attn.out',
    'self_attn_layer_norm': 'attn_ln', 'encoder_attn.q_proj': 'cross_attn.query',
    'encoder_attn.v_proj': 'cross_attn.value', 'encoder_attn.out_proj': 'cross_attn.out',
    'encoder_attn_layer_norm': 'cross_attn_ln', 'fc1': 'mlp.0', 'fc2': 'mlp.2',
    'final_layer_norm': 'mlp_ln',
    'encoder.layer_norm.bias': 'encoder.ln_post.bias',
    'encoder.layer_norm.weight': 'encoder.ln_post.weight',
    'encoder.embed_positions.weight': 'encoder.positional_embedding',
    'decoder.layer_norm.bias': 'decoder.ln.bias',
    'decoder.layer_norm.weight': 'decoder.ln.weight',
    'decoder.embed_positions.weight': 'decoder.positional_embedding',
    'decoder.embed_tokens.weight': 'decoder.token_embedding.weight',
    'proj_out.weight': 'decoder.proj.weight',
}


def bytes_to_unicode():
    bs = (list(range(ord("!"), ord("~") + 1))
          + list(range(ord("¡"), ord("¬") + 1))
          + list(range(ord("®"), ord("ÿ") + 1)))
    cs = bs[:]
    n = 0
    for b in range(256):
        if b not in bs:
            bs.append(b)
            cs.append(256 + n)
            n += 1
    return dict(zip(bs, [chr(c) for c in cs]))


def convert(model_dir: Path, out: Path) -> None:
    for name in ("config.json", "model.safetensors", "vocab.json",
                 "mel_filters.npz"):
        if not (model_dir / name).is_file():
            sys.exit(f"missing {model_dir / name}")
    h = json.load(open(model_dir / "config.json"))
    tokens = json.load(open(model_dir / "vocab.json", encoding="utf8"))
    with np.load(model_dir / "mel_filters.npz") as f:
        filters = f[f"mel_{h['num_mel_bins']}"]
    with open(out, "wb") as fout:
        for v in [0x67676d6c, h["vocab_size"], h["max_source_positions"],
                  h["d_model"], h["encoder_attention_heads"],
                  h["encoder_layers"], h["max_target_positions"], h["d_model"],
                  h["decoder_attention_heads"], h["decoder_layers"],
                  h["num_mel_bins"], 1]:
            fout.write(struct.pack("i", v))
        fout.write(struct.pack("ii", filters.shape[0], filters.shape[1]))
        filters.astype(np.float32).tofile(fout)
        byte_decoder = {v: k for k, v in bytes_to_unicode().items()}
        fout.write(struct.pack("i", len(tokens)))
        for key, _ in sorted(tokens.items(), key=lambda x: x[1]):
            text = bytearray([byte_decoder[c] for c in key])
            fout.write(struct.pack("i", len(text)))
            fout.write(text)

        with safe_open(str(model_dir / "model.safetensors"),
                       framework="numpy") as f:
            names = list(f.keys())
            print(len(names), "tensors; sample:", names[:3])
            for src in names:
                if src == "proj_out.weight":
                    continue
                nn = src.split(".")[1:]
                if len(nn) > 1 and nn[1] == "layers":
                    nn[1] = "blocks"
                    mid = ".".join(nn[3:-1])
                    if mid == "encoder_attn.k_proj":
                        mapped = ("attn.key" if nn[0] == "encoder"
                                  else "cross_attn.key")
                    else:
                        mapped = CONV_MAP[mid]
                    name = ".".join(nn[:3] + [mapped] + nn[-1:])
                else:
                    name = ".".join(nn)
                    name = CONV_MAP.get(name, name)
                data = np.squeeze(f.get_tensor(src))
                if name in ("encoder.conv1.bias", "encoder.conv2.bias"):
                    data = data.reshape(data.shape[0], 1)
                ftype = 1
                if (len(data.shape) < 2
                        or name in ("encoder.conv1.bias", "encoder.conv2.bias",
                                    "encoder.positional_embedding",
                                    "decoder.positional_embedding")):
                    data = data.astype(np.float32)
                    ftype = 0
                else:
                    data = data.astype(np.float16)
                s = name.encode()
                fout.write(struct.pack("iii", len(data.shape), len(s), ftype))
                for i in range(len(data.shape)):
                    fout.write(struct.pack("i", data.shape[len(data.shape) - 1 - i]))
                fout.write(s)
                data.tofile(fout)
    print("done", out)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model-dir", required=True, type=Path,
                        help="dir with config.json, model.safetensors, "
                             "vocab.json, mel_filters.npz")
    parser.add_argument("--output", required=True, type=Path,
                        help="ggml .bin file to write")
    args = parser.parse_args()
    convert(args.model_dir, args.output)


if __name__ == "__main__":
    main()
