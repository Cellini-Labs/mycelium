# Third-party notices

Mycelium's own code is under the [MIT licence](../LICENSE). What belongs to others is listed here and keeps its own licence.

**Names and logos:** the licence covers the code of Mycelium only. It gives no right to the names or logos of Mycelium and Cellini Labs, including the app's icon. If you publish a changed version, give it another name and icon.

**The app you download** has [Sparkle](https://github.com/sparkle-project/Sparkle) 2.11.1 in it, which finds and installs new versions. It is under the MIT licence, with smaller parts by others under BSD, MIT and zlib licences. Its [full licence text](https://github.com/sparkle-project/Sparkle/blob/2.11.1/LICENSE) is also in the app, in `Contents/Resources/Sparkle-LICENSE`.

**The pictures in the README** have their letters drawn from [Inter](https://github.com/rsms/inter), under the SIL Open Font License. The font itself is not in this repository.

**The pages and photos in the README's pictures** belong to their authors and keep their Creative Commons licences. [Each one is listed](pictures/credits.md).

**Services you can turn on:** Claude, by Anthropic, and GPT, by OpenAI, each with your own key and under that company's terms. Mycelium is not made or endorsed by Anthropic, OpenAI, Apple, Google, Meta or any other company named here.

**To run Qwen,** the app has `llama-server` in it, made by [`llama.sh`](../recorder/llama.sh) from the source of llama.cpp b13714, without its chat website and without code for secure connections. The full licence texts are in the app, in `Contents/Resources/llama.cpp-LICENSES`:

| Part | Licence |
|---|---|
| [llama.cpp](https://github.com/ggml-org/llama.cpp) and ggml, with YaRN and parts of [llamafile](https://github.com/mozilla-ai/llamafile) | MIT |
| [cpp-httplib](https://github.com/yhirose/cpp-httplib) | MIT |
| [nlohmann/json](https://github.com/nlohmann/json) | MIT |
| [Wuffs](https://github.com/google/wuffs) | MIT or Apache 2.0 |
| [xxHash](https://github.com/Cyan4973/xxHash) | BSD 2-Clause |
| [rotate-bits](https://github.com/jb55/rotate-bits.h) | MIT |
| [miniaudio](https://miniaud.io), [subprocess.h](https://github.com/sheredom/subprocess.h), SHA-1 by Steve Reid and SHA-256 by Igor Pavlov | Public domain |

Everything else in the app is Mycelium's own or Apple's. There are no models or fonts from anyone else.

**Qwen itself is not in the app.** If you press **Download Qwen**, your Mac gets [Qwen3.5 9B](https://huggingface.co/Qwen/Qwen3.5-9B), made by the Qwen team and [made smaller by Unsloth](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF), directly from Hugging Face. It is under the [Apache 2.0 licence](https://huggingface.co/Qwen/Qwen3.5-9B/blob/main/LICENSE). Mycelium is not made or endorsed by them or by Hugging Face.

**Projects we studied** are listed in [research/](../research/README.md). Their code is not used.
