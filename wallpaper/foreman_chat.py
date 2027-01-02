"""Where Foreman's local model and its list of ideas are on this PC, and how a turn is written for the model.
Optional: without llama.cpp and the model file, Foreman stays quiet and everything else works."""
import os
from pathlib import Path

HOME = Path.home()
CATALOG = HOME / "Documents/Foreman/output/discussion-suggestions.json"
CLI = Path(os.environ["LOCALAPPDATA"]) / "Microsoft/WinGet/Packages/ggml.llamacpp_Microsoft.Winget.Source_8wekyb3d8bbwe/llama-completion.exe"
MODEL = HOME / ".cache/huggingface/hub/models--unsloth--Qwen2.5-Coder-7B-Instruct-GGUF/snapshots/0ecf11859560b2bf42e703207f9371186d02245f/Qwen2.5-Coder-7B-Instruct-Q4_K_M.gguf"


def turn(role, text):
    return "<|im_start|>" + role + "\n" + text.replace("<|", "< |").replace("\x00", " ") + "<|im_end|>\n"
