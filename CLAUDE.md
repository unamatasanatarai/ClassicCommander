# Project Guidelines

## Code Complexity & CRAP Threshold (<= 6)

When writing or modifying Swift code under `Sources/App/`, keep every function at or below a **CRAP score of 6.0**:

$$\text{CRAP}(m) = \text{comp}(m)^2 \times (1 - \text{cov}(m))^3 + \text{comp}(m) \le 6.0$$

In practice:
- Keep cyclomatic complexity $\le 5$ per function (extract small, single-purpose helpers, use early returns, and avoid deep nesting).
- Write unit tests in `Tests/AppTests/` for any function with branching ($\text{comp} \ge 2$); untested functions must have complexity $\le 2$ (and ideally $1$).
- After editing code, run `./tools/crap/run.sh --recompute` (or `make crap` once coverage is fresh) to verify that no new or modified function exceeds the CRAP 6.0 threshold against `tools/crap/baseline.json`.
- If any function you added or modified fails the gate, refactor to reduce complexity and/or add unit tests until it passes—do not update the baseline (`make crap-baseline`) to hide regressions.
