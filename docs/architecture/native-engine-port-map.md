# Native engine port map

The Rust engine under `src/engine/` is represented by the C++20 engine API in
`native/include/miora/engine.hpp`. The initial native migration consolidated
several small Rust modules into `native/src/engine.cpp`; the engine was not
missing, but the file layout did not mirror the Rust module layout.

| Rust reference module | Native implementation |
| --- | --- |
| `bayesian.rs` | `CycleLengthPosterior` in `native/src/engine.cpp` |
| `changepoint.rs` | `detect_cycle_regimes` |
| `cycle_estimator.rs` | `estimate_next_period`, `estimate_next_period_at`, `estimate_next_period_baseline` |
| `cycle_phase.rs` | `BleedingDurationPosterior`, `estimate_bleeding_duration`, `estimate_cycle_phase` |
| `hierarchical.rs` | `infer_cycle_length`, `HierarchicalPosterior::predictive_cdf`, `hierarchical_binary_probability` |
| `math.rs` | private normal-CDF, error-function, log-gamma, and regularized-gamma helpers |
| `observation.rs` | `CycleObservation` |
| `statistics.rs` | `mean`, `median`, `median_absolute_deviation` |
| `survival/{gamma,weibull}.rs` | private Gamma and Weibull model implementations in `native/src/engine.cpp` |
| `survival/mod.rs` | `predict_next_cycle` and survival quantile fitting |
| `symptom_model.rs` | `probability_on_cycle_day` |
| `validation.rs` | `native/src/validation.cpp` |

## Parity and validation policy

- Preserve the Rust model's constants, candidate grids, prior weights, censoring
  rules, quantile search range, and phase-classification boundaries.
- Keep native input validation stricter for malformed/non-finite public inputs;
  valid persisted dates and valid observations follow the reference model.
- Use the same error-function approximation as the Rust math module. A platform
  `std::erf` implementation can move a floating-point CDF across an integer-day
  quantile boundary.
- Use a total floating-point ordering for medians, matching Rust's
  `f64::total_cmp`; ordinary C++ comparison does not define a strict weak
  ordering when NaNs are present.
- Guard floating-point-to-integer conversion before quantile-day enumeration.
- Native tests cover posterior normalization, changepoint mass, survival
  quantile ordering, phase probability normalization across cycle days,
  future-date exclusion, symptom sparsity, and rolling-origin metric validity.

The C++ engine is the runtime implementation for the native Android app. Rust
remains a reference implementation during migration and is not linked into the
Android binary.
