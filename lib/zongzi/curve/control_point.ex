defmodule Zongzi.Curve.ControlPoint do
  @moduledoc """
  A tick-based control point.
  """

  @type t :: %__MODULE__{
          tick: non_neg_integer(),
          value: float(),
          extra: %{atom() => any()}
        }

  defstruct [:tick, :value, extra: %{}]

  def get_extra(%__MODULE__{extra: extra}, field) when is_atom(field), do: Map.get(extra, field)

  def get_extra(%__MODULE__{} = control_point, fields) when is_list(fields),
    do: Map.new(fields, &get_extra(control_point, &1))

  def put_extra(%__MODULE__{extra: extra} = control_point, {key, value}) when is_atom(key),
    do: %{control_point | extra: Map.put(extra, key, value)}

  def put_extra(%__MODULE__{extra: extra} = control_point, kv) when is_map(kv),
    do: %{control_point | extra: Map.merge(extra, kv)}

  def update_extra(%__MODULE__{extra: extra} = control_point, field, new_value),
    do: %{
      control_point
      | extra:
          case Map.fetch(extra, field) do
            {:ok, _value} -> %{extra | field => new_value}
            :error -> Map.put(extra, field, new_value)
          end
    }
end
