defmodule Zongzi.Curve.Chunk do
  @moduledoc "A curve segment."
  # Adapter + container pattern: behaviour callbacks live on the adapter module.
  # container.points[].tick is an offset relative to start_tick.
  # end_tick is computed on demand as adapter.span(container) + start_tick and not stored.

  alias Zongzi.Util.ID

  @type t :: %__MODULE__{
          id: ID.t(),
          adapter: module(),
          container: struct(),
          start_tick: non_neg_integer(),
          rasterized: term() | nil,
          extra: map()
        }
  use Zongzi.Util.Model,
    keys: [:id, :adapter, :container, :start_tick, rasterized: nil, extra: %{}],
    id_prefix: "CurveChunk_"
end
