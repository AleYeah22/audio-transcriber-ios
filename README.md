# Audio Transcriber

App de iPhone que transcribe y resume audios (pensada para WhatsApp, funciona con cualquier app) **100 % en el dispositivo**, sin internet ni servidores.

| Tus audios | Resumen y transcripción | Memos |
|:---:|:---:|:---:|
| <img src="docs/list.png" width="250" alt="Lista de audios transcritos con su resumen y palabras clave"> | <img src="docs/detail.png" width="250" alt="Resumen, palabras clave y transcripción de un audio"> | <img src="docs/memos.png" width="250" alt="Memos: un chat contigo mismo con fecha y hora"> |

<sub>Capturas con datos de ejemplo.</sub>

- **Transcripción:** [WhisperKit](https://github.com/argmaxinc/WhisperKit) — Whisper Small o Large v3 Turbo (Core ML / Neural Engine).
- **Resumen:** [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm) — Qwen3 1.7B, Qwen3.5 2B o Qwen3 4B (4-bit, GPU).
- **Chat:** conversación general o sobre un audio concreto, con el mismo modelo Qwen del resumen.
- **Memos:** un chat contigo mismo, sin IA, con fecha y hora en cada mensaje.
- Español e inglés, interfaz en español. Objetivo: iPhone 15 (sin Apple Intelligence), iOS 27.

## Instalar

Descarga el IPA sin firmar desde [Releases](https://github.com/AleYeah22/audio-transcriber-ios/releases), fírmalo con tu certificado e instálalo. Los modelos de IA se descargan al abrir la app por primera vez.

## Compilar un IPA sin firmar

```sh
xcodebuild -downloadComponent MetalToolchain   # una vez, necesario para MLX
xcodebuild -project Transcriber.xcodeproj -scheme Transcriber \
  -destination 'generic/platform=iOS' -configuration Release \
  -derivedDataPath build/dd -skipMacroValidation -skipPackagePluginValidation \
  CODE_SIGNING_ALLOWED=NO build
mkdir -p build/Payload && cp -R build/dd/Build/Products/Release-iphoneos/Transcriber.app build/Payload/
(cd build && zip -qry Transcriber.ipa Payload && rm -rf Payload)
```

Firma `build/Transcriber.ipa` con tu certificado e instálalo.

## Notas

- La primera transcripción tras instalar/actualizar tarda 5–10 min: iOS prepara el modelo Whisper para el Neural Engine.
- El resumen con IA usa la GPU, que iOS no permite en segundo plano: si sales de la app, el proceso se detiene y se puede reprocesar.

## Licencia

[MIT](LICENSE). Las licencias de las bibliotecas incluidas están en [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Los modelos de IA no se incluyen y tienen sus propias licencias.
