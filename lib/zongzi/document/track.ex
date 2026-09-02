defmodule Zongzi.Document.Track do
  @moduledoc """
  ...
  """

  @type track_type :: :audio | :vocal
  @allow_track_type [:audio, :vocal]

  @type element :: any()

  @type span :: {non_neg_integer(), non_neg_integer()}

  @type t :: %__MODULE__{
          id: Zongzi.Util.ID.t(t()),
          type: track_type(),
          space: Tamale.Space.t(),
          spans: %{Tamale.id() => span()},
          elements: %{Tamale.id() => element()}
        }
  defstruct [:id, :type, :space, spans: %{}, elements: %{}]

  @spec new(any(), any()) :: {:error, term()} | {:ok, Zongzi.Document.Track.t()}
  def new(_id, type) when type not in @allow_track_type, do: {:error, {:invalid_track_type, type}}
  def new(id, _type) when not is_binary(id), do: {:error, {:invalid_track_id, id}}
  def new(id, type), do: {:ok, %__MODULE__{id: id, type: type, space: Tamale.Space.new!()}}

  # ---- 查询操作 ----

  @spec span_of(t(), Tamale.id()) :: {:error, reason :: term()} | {:ok, span()}
  def span_of(%__MODULE__{spans: spans}, element_id) do
    case Map.fetch(spans, element_id) do
      {:ok, element} -> {:ok, element}
      :error -> {:error, {:element_not_found, element_id}}
    end
  end

  @spec element_of(t(), Tamale.id()) :: {:error, reason :: term()} | {:ok, element()}
  def element_of(%__MODULE__{elements: elements}, element_id) do
    case Map.fetch(elements, element_id) do
      {:ok, element} -> {:ok, element}
      :error -> {:error, {:element_not_found, element_id}}
    end
  end

  def ordered_ids(%__MODULE__{space: %Tamale.Space{ids: ids}}), do: ids

  # ---- 编辑操作 ----
  # 流程：
  # 手势(track, ...) do
  #   with :ok <- validate_手势政策(track.type, ...),
  #       {:ok, space} <- Space.apply_batch(...),
  #       elements <- 载荷钩子(track.type, ...) do
  #     {:ok, sync(track, space, elements)}
  #   end
  # end

  # def insert(track, element, span, after_id)
  def insert(%__MODULE__{type: _track_type} = track, _element, span, _after_id) do
    with :ok <- validate_span(span) do
      # ...
      {:ok, track}
    end
  end

  # def validate_insert

  # def delete(%__MODULE__{} = track, id) do
  #   Tamale.Space.apply_batch()
  # end

  # def validate_delete

  # ---- 检查 ----

  defp validate_span({start, stop})
       when is_integer(start) and is_integer(stop) and start >= 0 and start < stop,
       do: :ok

  defp validate_span(bad), do: {:error, {:invalid_span, bad}}

  # ---- Helpers ----
  # -- 通用 --

  # -- Vocal 轨道独有的 --
end
