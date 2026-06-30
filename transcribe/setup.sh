#!/usr/bin/env bash
# One-time setup: clone whisper.cpp, large-v3 model, CoreML, build.
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"
WHISPER_DIR="$DIR/whisper.cpp"
MODEL="large-v3"

echo "==> Checking dependencies"
if ! command -v python3 &>/dev/null; then
    echo "error: python3 not found"; exit 1
fi
if ! command -v cmake &>/dev/null; then
    echo "error: cmake not found (brew install cmake)"; exit 1
fi
if [ -d "/Applications/Xcode.app" ]; then
    sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
elif ! xcrun --find coremlc &>/dev/null; then
    echo "error: coremlc not found — install Xcode from the App Store (not just CLT)"; exit 1
fi

echo "==> Installing Python dependencies"
if python3 -c "import coremltools, ane_transformers, whisper, whisperx" &>/dev/null; then
    echo "   already installed, skipping"
else
    pip3 install -q coremltools ane_transformers openai-whisper whisperx
fi

echo "==> Cloning whisper.cpp"
if [ ! -d "$WHISPER_DIR" ]; then
    git clone https://github.com/ggerganov/whisper.cpp "$WHISPER_DIR"
else
    echo "   already cloned, skipping"
fi

cd "$WHISPER_DIR"

echo "==> Downloading model $MODEL (~3 GB)"
if [ ! -f "models/ggml-$MODEL.bin" ]; then
    bash models/download-ggml-model.sh "$MODEL"
else
    echo "   model already downloaded, skipping"
fi

echo "==> Generating CoreML model (may take 5-10 minutes)"
if [ ! -d "models/ggml-$MODEL-encoder.mlmodelc" ]; then
    bash models/generate-coreml-model.sh "$MODEL"
else
    echo "   CoreML model already exists, skipping"
fi

echo "==> Building whisper.cpp with CoreML"
cmake -B build -DWHISPER_COREML=ON
cmake --build build --config Release -j"$(sysctl -n hw.logicalcpu)"

echo "==> Installing into ~/.sic/"
SIC_HOME="$HOME/.sic"
mkdir -p "$SIC_HOME/models"
cp build/bin/whisper-cli "$SIC_HOME/whisper-cli"
cp "models/ggml-$MODEL.bin" "$SIC_HOME/models/"
cp -r "models/ggml-$MODEL-encoder.mlmodelc" "$SIC_HOME/models/"

echo ""
echo "Done. Binary and model installed into $SIC_HOME"
