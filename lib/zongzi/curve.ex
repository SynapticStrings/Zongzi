defmodule Zongzi.Curve do
  @moduledoc """
  Entry point for curve-related utilities.

  This is a remnant of the developer's early ideas and is unrelated to zongzi's
  mental model, but it is retained as a helper. For that, see `Zongzi.Intervention`,
  `Zongzi.Anchor`, and `Zongzi.Engine` instead of starting here.
  """

  # ## Scope

  # In the product model, curve parameter interventions contain:

  #     control points + boundary + raw value (raw value goes into `Intervention.snapshot`)

  # The **user-facing surface** (freehand drawing, straight/curve tools, overlapping cluster blending,
  # partial clearing) is intended to stay in the editor / caller side and **not enter the zongzi core**.

  # What currently exists under this namespace:

  # - `Curve.ControlPoint` / `Curve.Chunk` — lightweight data structures
  # - `Curve.Adapter` + Bezier / CatmullRom — sampling along a tick sequence (rasterization)

  # Not promised: Cluster blending pipeline, editing UX, or integration with Tempo curves.
  # For high-performance rasterization, downstream code can replace the adapter with a NIF.

  # For the adversarial loop, see `Intervention`, `Anchor`, and `Engine` instead of starting here.
end
