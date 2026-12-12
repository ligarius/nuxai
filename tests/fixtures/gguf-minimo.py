#!/usr/bin/env python3
"""Genera un modelo GGUF mínimo (arquitectura llama, pesos fijos sin sentido).

Sirve para probar la integración del gateway con llama-server sin descargar
nada: no responde nada útil, solo demuestra que el motor carga un modelo y
genera tokens. Los modelos reales se descargan con suma fijada (ADR 0013).

Uso: gguf-minimo.py SALIDA.gguf [--embd N] [--capas N]
(--embd 1024 --capas 24 da unos 400 MB: sirve para medir si el motor libera la RAM.)
Requiere python3-gguf y python3-numpy (Ubuntu 26.04, mismo origen que llama.cpp).
"""

import argparse
import sys

import gguf
import numpy as np

N_HEAD = 4
N_CTX = 4096

CHATML = (
    "{% for m in messages %}<|im_start|>{{ m['role'] }}\n{{ m['content'] }}<|im_end|>\n"
    "{% endfor %}{% if add_generation_prompt %}<|im_start|>assistant\n{% endif %}"
)


def pesos(forma: tuple[int, ...], semilla: int) -> np.ndarray:
    """Pesos deterministas sin generador aleatorio: no cambian entre versiones de numpy."""
    n = int(np.prod(forma))
    x = np.sin(np.arange(n, dtype=np.float64) * 0.7311 + semilla) * 0.08
    return x.astype(np.float32).reshape(forma)


def main() -> int:
    ap = argparse.ArgumentParser(description="Genera un GGUF mínimo para pruebas.")
    ap.add_argument("salida")
    ap.add_argument("--embd", type=int, default=64, help="dimensión de embedding (múltiplo de 4)")
    ap.add_argument("--capas", type=int, default=2, help="número de bloques")
    args = ap.parse_args()
    n_embd, n_ff, n_layer = args.embd, 2 * args.embd, args.capas

    # Vocabulario SentencePiece mínimo: 3 de control y los 256 bytes. Los bytes
    # no ASCII se marcan de control: siguen sirviendo para tokenizar cualquier
    # entrada, pero no se escriben en la salida, que así siempre es UTF-8 válido
    # (llama-server responde 500 si el texto generado no lo es).
    tokens = [b"<unk>", b"<s>", b"</s>"] + [f"<0x{i:02X}>".encode() for i in range(256)]
    tipos = [gguf.TokenType.UNKNOWN, gguf.TokenType.CONTROL, gguf.TokenType.CONTROL]
    tipos += [gguf.TokenType.BYTE if i < 0x80 else gguf.TokenType.CONTROL for i in range(256)]
    n_vocab = len(tokens)

    w = gguf.GGUFWriter(args.salida, "llama")
    w.add_name("nuxai-prueba-minimo")
    w.add_license_name("GPL-3.0-only")
    w.add_context_length(N_CTX)
    w.add_embedding_length(n_embd)
    w.add_feed_forward_length(n_ff)
    w.add_block_count(n_layer)
    w.add_head_count(N_HEAD)
    w.add_head_count_kv(N_HEAD)
    w.add_rope_dimension_count(n_embd // N_HEAD)
    w.add_layer_norm_rms_eps(1e-5)
    w.add_file_type(gguf.LlamaFileType.ALL_F32)
    w.add_tokenizer_model("llama")
    w.add_token_list(tokens)
    w.add_token_scores([0.0] * n_vocab)
    w.add_token_types(tipos)
    w.add_unk_token_id(0)
    w.add_bos_token_id(1)
    w.add_eos_token_id(2)
    w.add_chat_template(CHATML)

    # Formas en orden numpy (filas = salidas); gguf las invierte al escribir.
    w.add_tensor("token_embd.weight", pesos((n_vocab, n_embd), 1))
    w.add_tensor("output_norm.weight", np.ones(n_embd, dtype=np.float32))
    w.add_tensor("output.weight", pesos((n_vocab, n_embd), 2))
    for b in range(n_layer):
        s = 10 * (b + 1)
        w.add_tensor(f"blk.{b}.attn_norm.weight", np.ones(n_embd, dtype=np.float32))
        w.add_tensor(f"blk.{b}.attn_q.weight", pesos((n_embd, n_embd), s + 1))
        w.add_tensor(f"blk.{b}.attn_k.weight", pesos((n_embd, n_embd), s + 2))
        w.add_tensor(f"blk.{b}.attn_v.weight", pesos((n_embd, n_embd), s + 3))
        w.add_tensor(f"blk.{b}.attn_output.weight", pesos((n_embd, n_embd), s + 4))
        w.add_tensor(f"blk.{b}.ffn_norm.weight", np.ones(n_embd, dtype=np.float32))
        w.add_tensor(f"blk.{b}.ffn_gate.weight", pesos((n_ff, n_embd), s + 5))
        w.add_tensor(f"blk.{b}.ffn_up.weight", pesos((n_ff, n_embd), s + 6))
        w.add_tensor(f"blk.{b}.ffn_down.weight", pesos((n_embd, n_ff), s + 7))

    w.write_header_to_file()
    w.write_kv_data_to_file()
    w.write_tensors_to_file()
    w.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
