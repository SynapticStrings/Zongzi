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

  # -- 插入 --

  @spec insert(t(), Tamale.id(), element(), span(), Tamale.id() | :head) ::
          {:ok, t()} | {:error, term()}
  def insert(%__MODULE__{} = track, id, element, span, after_id) do
    with :ok <- validate_span(span),
         :ok <- validate_insert(track.type, element, span, track.spans),
         {:ok, space} <-
           Tamale.Space.apply_batch(track.space, [%Tamale.Op.Insert{id: id, after_id: after_id}]) do
      {:ok,
       %{
         track
         | space: space,
           spans: Map.put(track.spans, id, span),
           elements: Map.put(track.elements, id, element)
       }}
    end
  end

  # def insert_many(%__MODULE__{} = track, elemnents_with_id, after_id) do
  #   with :ok <- Enum.filter(elemnents_with_id, fn {_id, _ele, span} -> res = validate_span(span); match?({:error, _}, res) end),
  #        :ok <- validate_insert(track.type, element, span, track.spans),
  #        {:ok, space} <-
  #          Tamale.Space.apply_batch(track.space, [%Tamale.Op.Insert{id: id, after_id: after_id}]) do
  #     {:ok,
  #      %{
  #        track
  #        | space: space,
  #          spans: Map.put(track.spans, id, span),
  #          elements: Map.put(track.elements, id, element)
  #      }}
  #   end
  # end

  defp validate_insert(:vocal, _element, span, spans) do
    case Enum.find(spans, fn {_id, other} -> overlap?(span, other) end) do
      nil -> :ok
      {collided_id, _} -> {:error, {:vocal_overlap_rejected, span, collided_id}}
    end
  end

  defp validate_insert(:audio, _element, _span, _spans), do: :ok

  # def delete(%__MODULE__{} = track, id) do
  #   Tamale.Space.apply_batch()
  # end

  # def validate_delete

  # ---- 检查 ----

  def validate_span({start, stop})
      when is_integer(start) and is_integer(stop) and start >= 0 and start < stop,
      do: :ok

  def validate_span(bad), do: {:error, {:invalid_span, bad}}

  # ---- Helpers ----
  # -- 通用 --

  # -- Vocal 轨道独有的（主要是重叠相关的） --
  defp overlap?({s1, e1}, {s2, e2}), do: s1 < e2 and s2 < e1
end
