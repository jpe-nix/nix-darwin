# mac-studio serving notes

Notes for the `mlx` block in `lib/hosts/mac-studio.nix`. The module is the
code; this file holds the reasoning that does not fit in its comments (the
module sits at the file-size budget in `.file-size.yml`).

Serving detail that is not host-scoped lives in nix-ai's validated model catalog
(`modules/mlx/catalog-data.nix`): parser stacks, chat-template kwargs, and
per-class flag profiles. Add or fix serve args there, not here.

## Resident model selection

Catalog selection, preload roles, per-model concurrency and the
resident-worker count are projected from the role map for this host's class
(`lib/role-map-host.nix`, applied by `hosts/common/role-map.nix`). The host
file states only runtime posture. The previous model selections and the bench
that chose them are kept in
[mac-studio-model-history.md](./mac-studio-model-history.md).

One rule still governs every measurement on this host: confirm the loaded
checkpoint from the worker's own command line
(`lsof -i :PORT` -> pid -> `ps -p <pid>` reading `--model`). The server echoes
the requested name back, so a model id in a request or a response proves
nothing about which weights answered.

## Classes and roles

The `server` class keeps two resident workers and one swap model:

| Model | Class | Concurrency | Roles |
| --- | --- | --- | --- |
| Qwen4-35B-A3B-oQ6e-mtp | resident | 4 | best, default, coding, long |
| MiMo-9B-OptiQ-4bit | resident | 2 | fast, cheap, small, judge, recorder |
| GLM-OCR | swap | 2 | ocr |

The role map lists on-demand models once, so every Mac has the same ones. The registry (`services.aiStack.models`)
carries exactly the roles the map assigns to the class.

Both residents hold weights simultaneously. The OCR model has no server of its own: the Qwen4 server loads it on the
first request.

## Residency budget

See [mac-studio-residency.md](./mac-studio-residency.md): the
`maxResidentWorkers x memoryHardLimitGb <= ceiling` invariant, why the cushion
is ~0.6 GiB rather than 4, and why the limit sheds cache rather than refusing
allocations. `memoryHardLimitGb` derives from the ceiling and the resident
count; nothing sets it by hand.

## Serving concurrency

`proxy.concurrencyLimit` is `serveConcurrency = 2`, the admission ceiling. Each
model's own limit comes from the role map. A 2026-08-16 raise of the proxy
ceiling to 4 was reverted the same day: MLX batches concurrent sequences on
shared GPU compute, so on a compute-bound dense model more slots stretch latency
instead of adding throughput. Memory was never the binding constraint.

The published inventory keeps the MLX ceiling in `serving.mlx_llm_concurrency`,
separate from the active GPU profile's `serving.llm_concurrency`.

Qwen4's attention and KV-cache behavior comes from the catalog. Do not reuse
the previous dense 27B KV estimate for this model.

`maxResidentWorkers` counts workers, not in-flight requests. A request beyond a
model's concurrency is parked or 429'd by llama-swap's scheduler, never reaching
the worker.

## Preload

`preload` names one role per resident model, derived from the map. A preload
entry must name a role, not a model that reads as one: a role alias that
resolves to an unintended model once cost a multi-hour misdiagnosis of a
warmup-starvation incident (the actual cause was something kickstarting the
warmup agent in a tight loop). See nix-ai's `mlx-warmup.py` re-invocation bound.

The warmup deadline needs no adjustment per entry: nix-ai's `warmup-timeout.nix`
derives it as `healthCheckTimeout * len(preload) + 60`.

## No serving watchdog on this host

nix-ai's `launchd-watchdog.nix` has no serving backend to supervise on this
host, so the reap/kickstart/bootout recovery ladder never runs here. The brain
watchdog on the Hermes guest is the only automated recovery path for a wedged
model server.

## Document OCR (GLM-OCR)

`glm-ocr` reads text from a picture and is not a chat model. The oMLX server of the default model serves it from the
Hugging Face cache on every Mac.

- Send the picture without text and with temperature 0. The server adds the model's own prompt.
- Activation downloads the pinned snapshot when it is missing.
- The catalog's idle limit unloads the model, although this host sets `proxy.idleTtl = 0` for its residents.
