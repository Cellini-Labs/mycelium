# Third-party notices

Mycelium's own code is under the [MIT licence](../LICENSE). What belongs to others is listed here and keeps its own licence.

**Names and logos:** the licence covers the code of Mycelium only. It gives no right to the names or logos of Mycelium and Cellini Labs, including the app's icon. If you publish a changed version, give it another name and icon.

**The app you download** has [Sparkle](https://github.com/sparkle-project/Sparkle) 2.11.1 in it, which finds and installs new versions. It is under the MIT licence, with smaller parts by others under BSD, MIT and zlib licences. Its [full licence text](https://github.com/sparkle-project/Sparkle/blob/2.11.1/LICENSE) is also in the app, in `Contents/Resources/Sparkle-LICENSE`. Everything else is Mycelium's own or Apple's. There are no models or fonts from anyone else.

**The pictures in the README** have their letters drawn from [Inter](https://github.com/rsms/inter), under the SIL Open Font License. The font itself is not in this repository.

**The pages and photos in the README's pictures** belong to their authors and keep their Creative Commons licences. [Each one is listed](pictures/credits.md).

**Services you can turn on:** Claude, by Anthropic, and GPT, by OpenAI, each with your own key and under that company's terms. Mycelium is not made or endorsed by Anthropic, OpenAI, Apple, Google, Meta or any other company named here.

**If you add Qwen yourself** and build the app, `build.sh` puts `llama-server` into your own copy. It keeps the licence of llama.cpp inside the app. Before you give such a copy to someone else, add the full licence texts of everything in that program:

| Part | Licence |
|---|---|
| [llama.cpp](https://github.com/ggml-org/llama.cpp) and ggml | MIT |
| [cpp-httplib](https://github.com/yhirose/cpp-httplib) | MIT |
| [nlohmann/json](https://github.com/nlohmann/json) | MIT |
| [BoringSSL](https://github.com/google/boringssl) | Apache 2.0, with older parts under other licences |
| [Qwen3.5 9B](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF), the model | Apache 2.0 |

**Projects we studied** are listed in [research/](../research/README.md). Their code is not used.
