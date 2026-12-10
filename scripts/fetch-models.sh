#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODELS="$ROOT/Models"
TRANSCRIBER="$MODELS/parakeet-tdt-ctc-110m"
VOCABULARY="$MODELS/parakeet-ctc-110m-coreml"
VOICE="$MODELS/campplus"
if [ ! -f "$VOICE/CamPlusPlus_v2.mlmodelc/coremldata.bin" ]; then
  hf download FluidInference/campplus-coreml --local-dir "$VOICE" \
    --include "CamPlusPlus_v2.mlmodelc/*" --include "CamPlusPreprocessor_v2.mlmodelc/*"
  rm -rf "$VOICE/.cache"
fi
if [ -f "$TRANSCRIBER/CtcHead.mlmodelc/coremldata.bin" ] && [ -f "$VOCABULARY/tokenizer.json" ]; then
  exit 0
fi
hf download FluidInference/parakeet-tdt-ctc-110m-coreml --local-dir "$TRANSCRIBER" \
  --include "Preprocessor.mlmodelc/*" --include "Decoder.mlmodelc/*" --include "JointDecision.mlmodelc/*" --include parakeet_vocab.json --include config.json
hf download FluidInference/parakeet-ctc-110m-coreml --local-dir "$VOCABULARY" \
  --include "MelSpectrogram.mlmodelc/*" --include "AudioEncoder.mlmodelc/*" --include "CtcHead.mlmodelc/*" --include vocab.json --include tokenizer.json --include tokenizer_config.json --include special_tokens_map.json --include config.json
rm -rf "$TRANSCRIBER/.cache" "$VOCABULARY/.cache"
mv "$VOCABULARY/CtcHead.mlmodelc" "$TRANSCRIBER/CtcHead.mlmodelc"
du -sh "$TRANSCRIBER" "$VOCABULARY" "$VOICE"
