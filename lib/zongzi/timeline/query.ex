defmodule Zongzi.Timeline.Query do
  @moduledoc """
  Read-only query primitives for `Timeline` with no side effects.

  Downstream modules (e.g. `Strategy` and windowing) use these primitives to determine anchor liveness, select hosts, and slice windows.

  Cell status is determined only by lookups in `tombstones` and `seq_map`, so write operations must:

  - write both the `nodes` linked list and `seq_map` on insert
  - remove entries from `nodes`, `seq_map`, and `tombstones` during GC

  There is no state in which a `seq_id` exists in `nodes` but is absent from both `tombstones` and `seq_map`.
  """

  alias Zongzi.Timeline
  alias Zongzi.Timeline.{SeqID, Neighborhood}

  @typedoc """
  Cell status.

  - `:active` — not a tombstone and present in `seq_map`
  - `:merge_tombstone` — tombstone still referenced in `seq_map` (merge keeps the mapping)
  - `:delete_tombstone` — tombstone no longer in `seq_map`
  - `:missing` — not in either table (GC'd or never inserted)
  """
  @type cell_status :: Neighborhood.status() | :missing

  @doc "Returns the cell status for the given `SeqID`."
  @spec status(Timeline.t(), SeqID.t()) :: cell_status()
  def status(%Timeline{} = timeline, seq_id) do
    cond do
      MapSet.member?(timeline.tombstones, seq_id) ->
        if Map.has_key?(timeline.seq_map, seq_id), do: :merge_tombstone, else: :delete_tombstone

      Map.has_key?(timeline.seq_map, seq_id) ->
        :active

      true ->
        :missing
    end
  end

  @doc "Returns whether the cell is alive and can host an anchor. Only `true` when `:active`."
  @spec active?(Timeline.t(), SeqID.t()) :: boolean()
  def active?(%Timeline{} = timeline, seq_id), do: status(timeline, seq_id) == :active

  @doc """
  Directed scan returning a list of candidate `SeqID`s ordered from nearest to farthest.

  ## Options

  - `:active_only` — skips tombstones (default `true`)
  - `:include_self` — default `false`
  - `:limit` — maximum number of candidates to return; `nil` means no limit
  - `:max_hops` — maximum number of cells to cross, including tombstone cells
  """
  @spec scan(Timeline.t(), SeqID.t(), :prev | :next, keyword()) :: [SeqID.t()]
  def scan(%Timeline{} = timeline, seq_id, direction, opts \\ [])
      when direction in [:prev, :next] do
    active_only? = Keyword.get(opts, :active_only, true)
    include_self? = Keyword.get(opts, :include_self, false)
    limit = Keyword.get(opts, :limit)
    max_hops = Keyword.get(opts, :max_hops)

    unless Timeline.has_node?(timeline, seq_id) do
      []
    else
      self_part =
        if include_self? and pass_filter?(timeline, seq_id, active_only?), do: [seq_id], else: []

      walked = walk_dir(timeline, seq_id, direction, active_only?, max_hops, limit)

      (self_part ++ walked) |> take_limit_list(limit)
    end
  end

  @doc """
  Focus neighborhood. `count` is the number of cells collected on each side (not the hop radius).

  ## Options

  - `:count` - number of cells to collect on each side, default 1
  - `:active_only` - include only active `SeqID`s, default `false`
  """
  @spec neighborhood(Timeline.t(), SeqID.t(), keyword()) :: Neighborhood.t()
  def neighborhood(%Timeline{} = timeline, seq_id, opts \\ []) do
    count = Keyword.get(opts, :count, 1)
    active_only? = Keyword.get(opts, :active_only, false)
    focus_status = status(timeline, seq_id)

    unless Timeline.has_node?(timeline, seq_id) do
      %Neighborhood{focus: seq_id, focus_status: :missing, left: [], right: []}
    else
      left = collect_cells(timeline, seq_id, :prev, count, active_only?)
      right = collect_cells(timeline, seq_id, :next, count, active_only?)
      %Neighborhood{focus: seq_id, focus_status: focus_status, left: left, right: right}
    end
  end

  @doc """
  Distance in cells between two nodes on the linked list, including tombstone cells.

  Returns `{:ok, hops}` or `{:error, :not_found}` if either node is not in the list.
  """
  @spec hops(Timeline.t(), SeqID.t(), SeqID.t()) ::
          {:ok, non_neg_integer()} | {:error, :not_found}
  def hops(%Timeline{} = timeline, a, b) do
    unless Timeline.has_node?(timeline, a) and Timeline.has_node?(timeline, b) do
      {:error, :not_found}
    else
      # Try to find b by walking forward from a.
      case count_hops_forward(timeline, a, b, 0) do
        {:found, n} ->
          {:ok, n}

        :not_found ->
          # Otherwise, walk forward from b to find a.
          case count_hops_forward(timeline, b, a, 0) do
            {:found, n} -> {:ok, n}
            :not_found -> {:error, :not_found}
          end
      end
    end
  end

  # ---- Private helpers ----

  defp pass_filter?(timeline, seq_id, true), do: active?(timeline, seq_id)
  defp pass_filter?(_timeline, _seq_id, false), do: true

  defp take_limit_list(list, nil), do: list
  defp take_limit_list(list, n) when is_integer(n) and n >= 0, do: Enum.take(list, n)

  # Pointer traversal: walks along the linked list, starting from hop 1.
  defp walk_dir(_timeline, _from, _dir, _active_only?, max_hops, _limit)
       when is_integer(max_hops) and max_hops <= 0,
       do: []

  defp walk_dir(timeline, from, dir, active_only?, max_hops, limit) do
    do_walk_dir(timeline, from, dir, active_only?, max_hops, limit, [], 0)
  end

  defp do_walk_dir(timeline, from, dir, active_only?, max_hops, limit, acc, hop) do
    next = next_in_dir(timeline, from, dir)

    cond do
      is_nil(next) ->
        Enum.reverse(acc)

      is_integer(max_hops) and hop + 1 > max_hops ->
        Enum.reverse(acc)

      is_integer(limit) and length(acc) >= limit ->
        Enum.reverse(acc)

      pass_filter?(timeline, next, active_only?) ->
        do_walk_dir(timeline, next, dir, active_only?, max_hops, limit, [next | acc], hop + 1)

      true ->
        do_walk_dir(timeline, next, dir, active_only?, max_hops, limit, acc, hop + 1)
    end
  end

  defp next_in_dir(timeline, seq, :next), do: Timeline.node_next(timeline, seq)
  defp next_in_dir(timeline, seq, :prev), do: Timeline.node_prev(timeline, seq)

  # Collects neighborhood cells: `count` cells per side.
  defp collect_cells(timeline, from, dir, count, active_only?) do
    do_collect_cells(timeline, from, dir, count, active_only?, [], 0)
  end

  defp do_collect_cells(_timeline, _from, _dir, count, _active_only?, acc, n) when n >= count,
    do: Enum.reverse(acc)

  defp do_collect_cells(timeline, from, dir, count, active_only?, acc, n) do
    next = next_in_dir(timeline, from, dir)

    if is_nil(next) do
      Enum.reverse(acc)
    else
      st = status(timeline, next)

      if active_only? and st != :active do
        # Skip tombstones without counting them toward the hop distance.
        do_collect_cells(timeline, next, dir, count, active_only?, acc, n)
      else
        cell = %{
          seq_id: next,
          status: st,
          hops_from_focus: n + 1
        }

        do_collect_cells(timeline, next, dir, count, active_only?, [cell | acc], n + 1)
      end
    end
  end

  # Hop count: walks toward `next` and counts steps.
  defp count_hops_forward(_timeline, nil, _target, _n), do: :not_found
  defp count_hops_forward(_timeline, target, target, n), do: {:found, n}

  defp count_hops_forward(timeline, current, target, n) do
    count_hops_forward(timeline, Timeline.node_next(timeline, current), target, n + 1)
  end
end
