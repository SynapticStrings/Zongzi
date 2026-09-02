defmodule Zongzi.Document.Track do
  @moduledoc """
  轨道实体。

  包括轨道本体以及操作手势的 Tamale 操作处理。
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

  @spec new(id, any()) :: {:error, term()} | {:ok, Zongzi.Document.Track.t()} when id: binary()
  def new(_id, type) when type not in @allow_track_type, do: {:error, {:invalid_track_type, type}}
  def new(id, _type) when not is_binary(id), do: {:error, {:invalid_track_id, id}}
  def new(id, type), do: {:ok, %__MODULE__{id: id, type: type, space: Tamale.Space.new!()}}

  # ---- 查询操作 ----

  @spec span_of(t(), Tamale.id()) :: {:error, reason :: term()} | {:ok, span()}
  def span_of(%__MODULE__{spans: spans}, span_id) do
    case Map.fetch(spans, span_id) do
      {:ok, span} -> {:ok, span}
      :error -> {:error, {:span_not_found, span_id}}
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
           Tamale.Space.apply_op(track.space, %Tamale.Op.Insert{id: id, after_id: after_id}) do
      {:ok,
       %{
         track
         | space: space,
           spans: Map.put(track.spans, id, span),
           elements: Map.put(track.elements, id, element)
       }}
    end
  end

  defp validate_insert(:vocal, _element, span, spans), do: valid_no_overlap(:vocal, span, spans)
  defp validate_insert(:audio, _element, _span, _spans), do: :ok

  # -- 删除 --

  def delete(%__MODULE__{space: space} = track, id) do
    with {:ok, space} <- Tamale.Space.apply_op(space, %Tamale.Op.Delete{id: id}) do
      {:ok,
       %{
         track
         | space: space,
           spans: Map.delete(track.spans, id),
           elements: Map.delete(track.elements, id)
       }}
    end
  end

  # -- 拖拽元素 --

  # def drag(track, id, new_span)
  # 约束 I ： span 长度不变
  # 约束 II （仅用于 :vocal）： 不和其他元素重叠
  @spec drag(t(), Tamale.id(), span()) :: {:ok, t()} | {:error, term()}
  def drag(%__MODULE__{space: space} = track, id, new_span) do
    spans_except_self = Map.delete(track.spans, id)

    with {:ok, old_span} <- fetch_span(track.spans, id),
         :ok <- validate_span(new_span),
         :ok <- span_stable(old_span, new_span),
         :ok <- valid_no_overlap(track.type, new_span, spans_except_self),
         {:ok, space} <-
           Tamale.Space.apply_op(space, %Tamale.Op.Retime{
             id: id,
             old_span: old_span,
             new_span: new_span
           }) do
      {:ok, %{track | space: space, spans: Map.put(spans_except_self, id, new_span)}}
    end
  end

  defp fetch_span(spans, id) do
    case Map.fetch(spans, id) do
      {:ok, span} -> {:ok, span}
      :error -> {:error, {:unknown_id, id}}
    end
  end

  defp span_stable({old_start, old_stop}, {new_start, new_stop}) do
    if new_stop - new_start == old_stop - old_start,
      do: :ok,
      else: {:error, {:drag_length_changed, {new_start, new_stop}}}
  end

  # -- 改边 --

  # def trim(track, id, new_span, anchor)
  # 约束（和 drag 不一样的是），`:anchor` 的那一边不变
  # 不重叠

  # -- 切割 --

  # def split(track, id, at, new_id)

  # -- 合并 --

  def merge(%__MODULE__{type: :audio}, ids), do: {:error, {:audio_merge_unsupported, ids}}

  # vocal 轨道则 %Op.Merge{ids, into: hd(ids)}

  # ---- 检查 ----

  @spec validate_span(any()) :: :ok | {:error, term()}
  def validate_span({start, stop})
      when is_integer(start) and is_integer(stop) and start >= 0 and start < stop,
      do: :ok

  def validate_span(bad), do: {:error, {:invalid_span, bad}}

  defp valid_no_overlap(:vocal, span, spans) do
    case Enum.find(spans, fn {_id, other} -> overlap?(span, other) end) do
      nil -> :ok
      {collided_id, _} -> {:error, {:vocal_overlap_rejected, span, collided_id}}
    end
  end

  defp valid_no_overlap(_, _span, _spans), do: :ok

  # ---- Helpers ----
  # -- 通用 --

  # -- Vocal 轨道独有的（主要是重叠相关的） --
  defp overlap?({s1, e1}, {s2, e2}), do: s1 < e2 and s2 < e1
end
