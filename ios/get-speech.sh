#!/bin/zsh
# Fetches the free Hebrew speech parts Tape needs (not kept in git because they're big).
# Runner: sherpa-onnx 2.0.4 + onnxruntime 1.32.0 (Apache 2.0 / MIT).
# Hebrew model: zipformer2-66m-streaming-he by Yakov Kolani, mirrored by ivrit.ai (CC BY 4.0).
set -e
cd "$(dirname "$0")"
mkdir -p Vendor Tape/Model
get() { # url, checksum, file
  if [ -f "$3" ] && [ "$(shasum -a 256 "$3" | cut -d' ' -f1)" = "$2" ]; then return; fi
  echo "Downloading ${3:t}…"; curl -fsSL -o "$3" "$1"
  [ "$(shasum -a 256 "$3" | cut -d' ' -f1)" = "$2" ] || { echo "${3:t} didn’t arrive intact. Try again."; rm -f "$3"; exit 1; }
}
if [ ! -d Vendor/sherpa-onnx.xcframework ]; then
  get https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v2.0.4-ios-static.xcframework.zip 4a4e58ea56acfb240003cb2fcf15c88117b3afbc75e779ab7fa12c7a005c8979 Vendor/sx.zip
  (cd Vendor && unzip -q -o sx.zip && rm sx.zip)
fi
if [ ! -d Vendor/onnxruntime.xcframework ]; then
  get https://github.com/csukuangfj/onnxruntime-libs/releases/download/v1.32.0/onnxruntime-ios-static-xcframework-1.32.0.xcframework.zip 2fd99488c8033955795fd5b8785cd7308486fdbff7ec304685e8fe2b83137172 Vendor/ort.zip
  (cd Vendor && unzip -q -o ort.zip && rm ort.zip)
fi
H=https://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he/resolve/main/sherpa-onnx
get $H/encoder.int8.onnx 6c6febcb74a09435315a1d872a6539f6e7fc2c333533f14c74edc0e85c49ffcd Tape/Model/encoder.int8.onnx
get $H/decoder.int8.onnx feb03e7c8aa761593a9284a6fa1e91259be3702de75f630062256c1a59c5a906 Tape/Model/decoder.int8.onnx
get $H/joiner.int8.onnx 1d2c6d8e6dabc5eb52de52e95718e9bdfbffbfe7ead3808fb5ffd74e83bd9cae Tape/Model/joiner.int8.onnx
get $H/tokens.txt e4ebb5e72a6aeef47437a55fa2308ebbedb7c51c557de7a89bf965c23ea9af4a Tape/Model/tokens.txt
echo "Hebrew speech is ready."
