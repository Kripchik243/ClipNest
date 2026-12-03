# Локальные зависимости

Тяжёлые модели и готовые сторонние программы не включены в репозиторий. Подготовьте их перед `./build.sh`. Названия файлов должны совпадать с таблицами ниже.

## Исполняемые программы

Разместите программы для macOS Apple Silicon в `Resources/tools/`, затем выполните `chmod +x Resources/tools/*`.

| Имя файла | Источник и проверенная версия |
|---|---|
| `ffmpeg` | FFmpeg 9.0.2, статическая Apple Silicon сборка [OSXExperts](https://osxexperts.net/), с libass и libx264 |
| `ffprobe` | Соответствующая статическая сборка FFprobe 9.0.2 с того же сайта |
| `yt-dlp` | [Официальные релизы yt-dlp](https://github.com/yt-dlp/yt-dlp/releases), файл `yt-dlp_macos`, переименовать в `yt-dlp` |
| `deno` | [Официальные релизы Deno](https://github.com/denoland/deno/releases), проверена версия 2.9.8, архив `deno-aarch64-apple-darwin.zip` |
| `whisper-cli` | Собрать из [whisper.cpp v1.8.3](https://github.com/ggml-org/whisper.cpp/tree/v1.8.3) |
| `llama-completion` | Собрать из [llama.cpp v1.0.0](https://github.com/ggml-org/llama.cpp/tree/v1.0.0) |

Пример сборки whisper.cpp из папки его исходников (нужен CMake):

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_METAL=OFF -DWHISPER_BUILD_TESTS=OFF -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0
cmake --build build --target whisper-cli -j 4
```

Пример сборки llama.cpp из папки его исходников:

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_METAL=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_SERVER=OFF -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0
cmake --build build --target llama-completion -j 4
```

Программы находятся в `build/bin/`. Перенесите нужный файл в `Resources/tools/`. Проверьте `otool -L`: для переносимой сборки зависимости не должны ссылаться на локальную установку Homebrew. Генерация речи и названий в приложении использует CPU.

## Модели

Разместите в `Resources/models/`:

| Файл | Источник |
|---|---|
| `ggml-base.bin` | [Whisper base multilingual](https://huggingface.co/ggerganov/whisper.cpp/blob/main/ggml-base.bin), около 150 МБ |
| `Qwen3-4B-Q4_K_M.gguf` | [Qwen3 4B Q4_K_M](https://huggingface.co/Qwen/Qwen3-4B-GGUF/blob/bc640142c66e1fdd12af0bd68f40445458f3869b/Qwen3-4B-Q4_K_M.gguf), около 2,5 ГБ |

При загрузке модели используйте содержимое файла, а не HTML страницы. Модели не нужно загружать в GitHub: каждый разработчик подготавливает их локально.

## Лицензии

Исходники приложения используют внешние программы как отдельные процессы. Среди сборок зависимостей есть GPL-компоненты. Перед распространением готового приложения проверьте условия конкретных включённых сборок и моделей. Копии лицензий находятся в `Resources/Licenses`.
