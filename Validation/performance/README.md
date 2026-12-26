# Performance measurement

`measure_cpu_memory.sh <label> <NOVA.app> <active-seconds>` launches NOVA directly (with `NOVA_UI_TESTING=1`, so the developer's settings are untouched), samples CPU and memory with `top`, and quits it.

- The first run measures idle, with the dashboard window open and no session.
- The second run starts a session at launch (`NOVA_UI_AUTOSTART=1`) and samples for the given number of seconds.

Each `top` sample averages over 2 seconds, so short bursts are visible but can be noisy. Compare builds under the same conditions, and repeat before drawing conclusions. The results and the open memory question are in `docs/TECHNICAL_VALIDATION.md`, section 15.

The view-update counts in section 15 used a temporary, uncommitted probe that counted body evaluations, written to a file from inside the sandboxed app. It was removed before release.
