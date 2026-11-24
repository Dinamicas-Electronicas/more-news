# SPDX-License-Identifier: MIT
"""Exercise packaged CPU models using the same local paths as the workers."""

import sys
from pathlib import Path

import ctranslate2
import spacy
from langdetect import detect
from sentence_transformers import SentenceTransformer
from transformers import AutoTokenizer


def main() -> None:
    models = Path(sys.argv[1])
    assert detect("Esta noticia explica el estado de la economía española.") == "es"
    assert spacy.load("es_core_news_lg")("Madrid es la capital de España.").ents
    assert spacy.load("en_core_web_lg")("London is the capital of England.").ents

    embeddings = SentenceTransformer(str(models / "embeddings"), device="cpu", local_files_only=True)
    assert embeddings.encode(["Una noticia sobre Madrid."]).shape == (1, 384)
    del embeddings

    tokenizer = AutoTokenizer.from_pretrained(str(models / "nllb-tokenizer"), local_files_only=True)
    tokenizer.src_lang = "eng_Latn"
    tokens = tokenizer.convert_ids_to_tokens(tokenizer.encode("A news story about Madrid."))
    translator = ctranslate2.Translator(str(models / "nllb-ct2"), device="cpu", compute_type="int8")
    result = translator.translate_batch([tokens], target_prefix=[["spa_Latn"]], max_decoding_length=40)
    assert len(result[0].hypotheses[0]) > 2
    print("Local inference passed: language detection, NER, embeddings and translation")


if __name__ == "__main__":
    main()
