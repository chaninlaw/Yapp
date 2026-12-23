# refine-llm

`refine.py` sends raw transcripts to a local LLM behind `llama-server` and counts restored and broken terms. `mapping.py` is the baseline without an LLM.

1. Start `llama-server -m <model.gguf> --port 18917 -ngl 99 -c 4096 -np 1`.
2. Run `python3 refine.py 18917 4B raw.json`.

`raw.json` maps a source name to its ten transcripts, in the order of `../input-method/sentences.txt`. Keep it out of the repo: the texts come from private recordings.
