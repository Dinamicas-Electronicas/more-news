# SPDX-License-Identifier: MIT
"""Render short WAV files with the bundled CPU voice engines."""

import sys
import tempfile
from pathlib import Path

import soundfile

sys.path.insert(0, str(Path(sys.argv[1]).resolve()))

from tts.config import TTSConfig
from tts.engine import ChatterboxEngine, MeloTTSEngine, OpenVoiceEngine, VoiceProfile


def main() -> None:
    config = TTSConfig.from_env()
    embedding = Path(config.openvoice_model_dir) / "base_speakers" / "es.pth"
    with tempfile.TemporaryDirectory() as directory:
        for engine_class in (ChatterboxEngine, MeloTTSEngine, OpenVoiceEngine):
            engine = engine_class(config)
            voice = VoiceProfile(engine=engine.name, language="es")
            if engine.name == "openvoice":
                voice.embedding_path = str(embedding)
            output = str(Path(directory) / f"{engine.name}.wav")
            engine.synthesize("Este es un boletín de noticias.", voice, output)
            assert soundfile.info(output).frames > 0
            print(f"Local voice synthesis passed: {engine.name}", flush=True)
            del engine


if __name__ == "__main__":
    main()
