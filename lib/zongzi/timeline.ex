defmodule Zongzi.Timeline do
  @moduledoc """
  The source of truth for note sequences; it only records the relationships between notes.

  Implemented as a doubly linked list.

  It is independent of a Note's lifecycle: after a Note is split, merged, or dragged,
  the `seq_id` sequence maintained by Timeline always reflects the latest total order.

  ## Data Fields

  - `head` / `tail` — head and tail pointers of the linked list (`nil` means the list is empty)
  - `nodes` — `%{SeqID.t() => {prev :: SeqID.t() | nil, next :: SeqID.t() | nil}}`, the doubly linked list
  - `seq_map` — reverse lookup from `seq_id` to `note_id`
  - `tombstones` — deleted `seq_id`s that remain in the linked list to preserve adjacency stability

  ## Recording Score Updates

  For a single note:

  - Append a note at the end
  - Insert a note at a specific position in the sequence (based on the current note positions)
  - Split or merge a specific note
  - Drag a note, which may change its order
  - Delete a note

  For batch operations:

  - Append multiple notes at once
  - Insert a batch of notes before or after a target note (`splice_before/3` and `splice_after/3`)
  - Delete several notes

  ## Query Primitives

  See `Zongzi.Timeline.Query`.

  ## Caller Responsibilities

  Timeline does not contain Note structs.

  The caller must separately synchronize its note snapshots (for example, `notes_by_seq`) after write operations.
  """

  alias Zongzi.{Util.ID, Score.Note}
  alias Zongzi.Timeline.{SeqID, Link, Validator}

  @type t :: %__MODULE__{
          track_id: ID.t(),
          head: SeqID.t() | nil,
          tail: SeqID.t() | nil,
          nodes: %{SeqID.t() => {prev_seq_id :: SeqID.t() | nil, next_seq_id :: SeqID.t() | nil}},
          seq_map: %{SeqID.t() => ID.t(Note)},
          tombstones: MapSet.t(SeqID.t()),
          next_seq: pos_integer()
        }

  defstruct [
    :track_id,
    head: nil,
    tail: nil,
    nodes: %{},
    seq_map: %{},
    tombstones: MapSet.new(),
    next_seq: 1
  ]

  @doc """
  Creates a blank timeline.

  ## Examples

      iex> Timeline.new("Track-a")
      {:ok, %Timeline{track_id: "Track-a", next_seq: 1}}
  """
  def new(track_id) do
    {:ok, %__MODULE__{track_id: track_id, next_seq: 1}}
  end

  @doc """
  Rebuilds a Timeline from serialized arguments.

  `note_order` → linked list, O(n).

  ## Attributes

    * `track_id` - Required
    * `note_order` - `[SeqID.t()]`, ordered list (may include tombstones)
    * `seq_map` — optional, defaults to `%{}`
    * `tombstones` - `[SeqID.t()]`, optional, defaults to `[]`
    * `next_seq` — optional, defaults to `max(note_order) + 1`

  ## Examples

      iex> Timeline.build(
      ...>   %{track_id: "t1", note_order: [],
      ...>   seq_map: %{}, tombstones: []})
      {:ok, %Timeline{track_id: "t1", next_seq: 1}}

      iex> Timeline.build(
      ...>   %{track_id: "t1", note_order: [1, 2],
      ...>   seq_map: %{1 => "N_a", 2 => "N_b"}, tombstones: [2]})
      {:ok, %Timeline{
        track_id: "t1",
        head: 1, tail: 2,
        nodes: %{1 => {nil, 2}, 2 => {1, nil}},
        seq_map: %{1 => "N_a", 2 => "N_b"},
        tombstones: MapSet.new([2]), next_seq: 3}
      }
  """
  @spec build(%{
          required(:track_id) => ID.t(),
          required(:note_order) => [SeqID.t()],
          optional(:seq_map) => %{SeqID.t() => ID.t(Note)},
          optional(:tombstones) => [SeqID.t()],
          optional(:next_seq) => pos_integer()
        }) :: {:ok, t()}
  def build(%{track_id: track_id, note_order: order} = attrs) do
    init_tl = %__MODULE__{
      track_id: track_id,
      seq_map: Map.get(attrs, :seq_map, %{}),
      tombstones: Map.get(attrs, :tombstones, []) |> MapSet.new(),
      next_seq: Map.get(attrs, :next_seq, default_next(order))
    }

    {:ok,
     Enum.reduce(order, init_tl, fn seq_id, tl -> unlink(tl, &Link.link_tail(&1, seq_id)) end)}
  end

  defp default_next([]), do: 1
  defp default_next(order), do: Enum.max(order) + 1

  @doc "Returns the full list of `seq_id`s (including tombstones)."
  @spec to_list(t()) :: [SeqID.t()]
  def to_list(%__MODULE__{head: nil}), do: []

  def to_list(%__MODULE__{nodes: nodes, head: head}) do
    do_to_list(nodes, head, [])
  end

  # Recursively traverses all nodes and appends the next one to the list.
  defp do_to_list(_nodes, nil, acc), do: Enum.reverse(acc)

  defp do_to_list(nodes, seq, acc) do
    {_, nxt} = Map.fetch!(nodes, seq)
    do_to_list(nodes, nxt, [seq | acc])
  end

  @doc "Returns whether the given `seq_id` is in the linked list."
  @spec has_node?(t(), SeqID.t()) :: boolean()
  def has_node?(%__MODULE__{nodes: nodes}, seq_id), do: Map.has_key?(nodes, seq_id)

  @doc "Returns the `NoteID` for the given `SeqID`."
  @spec note_id_for(t(), SeqID.t()) :: {:ok, ID.t(Note.t())} | :error
  def note_id_for(%__MODULE__{seq_map: seq_map}, seq_id), do: Map.fetch(seq_map, seq_id)

  @doc """
  Generates a new `SeqID` from the Timeline's internal counter.

  ## Examples

      iex> Timeline.new("Track-a") |> elem(1) |> Timeline.generate()
      {1, %Zongzi.Timeline{track_id: "Track-a", next_seq: 2}}

      iex> %Zongzi.Timeline{track_id: "Track-b", next_seq: 2} |> Timeline.generate()
      {2, %Zongzi.Timeline{track_id: "Track-b", next_seq: 3}}
  """
  @spec generate(t()) :: {SeqID.t(), t()}
  def generate(%__MODULE__{next_seq: next} = timeline),
    do: {next, %__MODULE__{timeline | next_seq: next + 1}}

  @doc "Validate Timeline."
  defdelegate validate(timeline), to: Validator

  # ---- CRUD (single note) ----

  @doc "Appends a note to the end of the Timeline."
  @spec insert_note(t(), Note.t()) :: {:ok, t(), Note.t()} | {:error, term()}
  def insert_note(%__MODULE__{} = timeline, %Note{} = note) do
    with {:ok, timeline, note, seq_id} <- update_timeline(timeline, note) do
      {:ok, unlink(timeline, &Link.link_tail(&1, seq_id)), note}
    end
  end

  @doc "Inserts a note before `target_seq`."
  @spec insert_note_before(t(), Note.t(), SeqID.t()) :: {:ok, t(), Note.t()} | {:error, term()}
  def insert_note_before(%__MODULE__{} = timeline, %Note{} = note, target_seq) do
    with :ok <- assert_has_node(timeline, target_seq),
         {:ok, timeline, note, seq_id} <- update_timeline(timeline, note) do
      {:ok, unlink(timeline, &Link.link_before(&1, seq_id, target_seq)), note}
    end
  end

  @doc "Inserts a note after `target_seq`."
  @spec insert_note_after(t(), Note.t(), SeqID.t()) :: {:ok, t(), Note.t()} | {:error, term()}
  def insert_note_after(%__MODULE__{} = timeline, %Note{} = note, target_seq) do
    with :ok <- assert_has_node(timeline, target_seq),
         {:ok, timeline, note, seq_id} <- update_timeline(timeline, note) do
      {:ok, unlink(timeline, &Link.link_after(&1, seq_id, target_seq)), note}
    end
  end

  # Ensures the counter keeps increasing monotonically.
  defp update_timeline(%__MODULE__{} = timeline, %Note{} = note) do
    cond do
      is_nil(note.seq_id) ->
        put_new(timeline, timeline.next_seq, note)

      note.seq_id >= timeline.next_seq ->
        put_new(timeline, note.seq_id, note)

      true ->
        {:error, {:seq_id_reused, note.seq_id, timeline.next_seq}}
    end
  end

  defp put_new(%__MODULE__{} = timeline, seq_id, note) do
    {:ok,
     %{
       timeline
       | next_seq: seq_id + 1,
         seq_map: Map.put(timeline.seq_map, seq_id, note.id)
     }, %{note | seq_id: seq_id}, seq_id}
  end

  @doc """
  Splits a note at `split_tick`, returning the two resulting notes.

  The second half is assigned a new `seq_id` and spliced after the original note.
  `attrs` is optional and forwarded to `Note.split/4` (for example, to give the second half a different lyric).
  """
  @spec split_note(t(), Note.t(), non_neg_integer(), ID.t(Note.t()), map() | keyword()) ::
          {:ok, t(), Note.t(), Note.t()} | {:error, term()}
  def split_note(%__MODULE__{} = timeline, %Note{} = note, split_tick, new_id, attrs \\ []) do
    seq_id = note.seq_id

    with :ok <- assert_has_node(timeline, seq_id),
         :ok <- assert_not_tombstone(timeline, seq_id),
         {:ok, before_note, after_note} <- Note.split(note, split_tick, new_id, attrs) do
      {new_seq, timeline} = generate(timeline)
      before_note = %{before_note | seq_id: seq_id}
      after_note = %{after_note | seq_id: new_seq}

      {head, tail, nodes} =
        Link.link_after({timeline.head, timeline.tail, timeline.nodes}, new_seq, seq_id)

      timeline = %{
        timeline
        | head: head,
          tail: tail,
          nodes: nodes,
          seq_map: Map.put(timeline.seq_map, new_seq, new_id)
      }

      {:ok, timeline, before_note, after_note}
    end
  end

  @doc "Moves `seq_id` to the position before or after `target_seq_id`."
  @spec move_note(t(), selected_seq_id :: SeqID.t(), target_seq_id :: SeqID.t(), :before | :after) ::
          {:ok, t()} | {:error, term()}
  def move_note(%__MODULE__{} = timeline, seq_id, target_seq, where)
      when where in [:before, :after] do
    with :ok <- assert_not_tombstone(timeline, seq_id),
         :ok <- assert_has_node(timeline, seq_id),
         :ok <- assert_has_node(timeline, target_seq) do
      if seq_id == target_seq do
        {:ok, timeline}
      else
        {:ok,
         unlink(timeline, fn link_tuple ->
           Link.unlink(link_tuple, seq_id)
           |> then(
             &case where do
               :before -> Link.link_before(&1, seq_id, target_seq)
               :after -> Link.link_after(&1, seq_id, target_seq)
             end
           )
         end)}
      end
    end
  end

  @doc """
  Merges two notes at the timeline level, invoking `Zongzi.Score.Note.merge/4` internally.

  `seq_id_2` becomes a tombstone, while `seq_id_1` is kept and points to `merged_note_id`.
  """
  @spec merge_notes(t(), Note.t(), Note.t(), ID.t(Note.t())) ::
          {:ok, t(), Note.t()} | {:error, term()}
  def merge_notes(%__MODULE__{} = timeline, %Note{} = note_a, %Note{} = note_b, merged_id) do
    s1 = note_a.seq_id
    s2 = note_b.seq_id

    with :ok <- assert_has_node(timeline, s1),
         :ok <- assert_has_node(timeline, s2),
         :ok <- assert_not_tombstone(timeline, s1),
         :ok <- assert_not_tombstone(timeline, s2),
         {:ok, merged} <- Note.merge(note_a, note_b, merged_id) do
      merged = %{merged | seq_id: s1}

      timeline = %__MODULE__{
        timeline
        | seq_map: Map.put(timeline.seq_map, s1, merged_id),
          tombstones: MapSet.put(timeline.tombstones, s2)
      }

      {:ok, timeline, merged}
    end
  end

  @doc "Deletes a `seq_id` by marking it as a tombstone (kept in the linked list to preserve adjacency stability)."
  @spec delete_note(t(), SeqID.t()) :: {:ok, t()} | {:error, term()}
  def delete_note(%__MODULE__{} = timeline, seq_id) do
    with :ok <- assert_has_node(timeline, seq_id),
         :ok <- assert_not_tombstone(timeline, seq_id) do
      timeline = %__MODULE__{
        timeline
        | seq_map: Map.delete(timeline.seq_map, seq_id),
          tombstones: MapSet.put(timeline.tombstones, seq_id)
      }

      {:ok, timeline}
    end
  end

  # ---- Batch operations ----

  # Generates a batch of SeqIDs.
  defp generate_batch(timeline, 0), do: {[], timeline}

  defp generate_batch(%__MODULE__{} = timeline, count) do
    start = timeline.next_seq
    {Enum.to_list(start..(start + count - 1)), %{timeline | next_seq: start + count}}
  end

  @doc """
  Batch splice: attaches a group of notes after `target_seq` as a whole. O(n) to build the sub-chain + O(1) splice.

  Notes are linked in the order they are passed in, and `seq_id`s are allocated automatically.
  """
  @spec splice_after(t(), [Note.t()], SeqID.t()) :: {:ok, t(), [Note.t()]} | {:error, term()}
  def splice_after(%__MODULE__{} = timeline, [], _target_seq) do
    {:ok, timeline, []}
  end

  def splice_after(%__MODULE__{} = timeline, notes, target_seq) when is_list(notes) do
    with :ok <- assert_has_node(timeline, target_seq) do
      {seq_ids, timeline} = generate_batch(timeline, length(notes))

      notes_with_seq =
        Enum.zip(notes, seq_ids)
        |> Enum.map(fn {note, sid} -> %{note | seq_id: sid} end)

      # Construct nodes in sub chain
      sub_nodes = Link.build_sub_chain(seq_ids)

      # Append seq_map
      seq_map =
        Enum.reduce(notes_with_seq, timeline.seq_map, fn n, acc ->
          Map.put(acc, n.seq_id, n.id)
        end)

      # splice: target_seq → first → ... → last → (old next)
      first = hd(seq_ids)
      last = List.last(seq_ids)
      {_, old_next} = Map.fetch!(timeline.nodes, target_seq)

      nodes =
        timeline.nodes
        |> Map.merge(sub_nodes)
        |> Link.put_next(target_seq, first)
        |> Link.put_prev(first, target_seq)

      nodes =
        if old_next do
          nodes |> Link.put_next(last, old_next) |> Link.put_prev(old_next, last)
        else
          nodes
        end

      tail = if old_next, do: timeline.tail, else: last

      {:ok, %{timeline | nodes: nodes, seq_map: seq_map, tail: tail}, notes_with_seq}
    end
  end

  @doc """
  Batch splice: attaches a group of notes before `target_seq` as a whole. O(n) to build the sub-chain + O(1) splice.

  Notes are linked in the order they are passed in, and `seq_id`s are allocated automatically.
  """
  @spec splice_before(t(), [Note.t()], SeqID.t()) :: {:ok, t(), [Note.t()]} | {:error, term()}
  def splice_before(%__MODULE__{} = timeline, [], _target_seq) do
    {:ok, timeline, []}
  end

  def splice_before(%__MODULE__{} = timeline, notes, target_seq) when is_list(notes) do
    with :ok <- assert_has_node(timeline, target_seq) do
      {seq_ids, timeline} = generate_batch(timeline, length(notes))

      notes_with_seq =
        Enum.zip(notes, seq_ids)
        |> Enum.map(fn {note, sid} -> %{note | seq_id: sid} end)

      # Construct nodes in sub chain
      sub_nodes = Link.build_sub_chain(seq_ids)

      # Prepend seq_map
      seq_map =
        Enum.reduce(notes_with_seq, timeline.seq_map, fn n, acc ->
          Map.put(acc, n.seq_id, n.id)
        end)

      # splice: (old prev) -> first -> ... -> last -> target_seq
      first = hd(seq_ids)
      last = List.last(seq_ids)
      {old_prev, _} = Map.fetch!(timeline.nodes, target_seq)

      nodes =
        timeline.nodes
        |> Map.merge(sub_nodes)
        |> Link.put_prev(target_seq, last)
        |> Link.put_next(last, target_seq)

      nodes =
        if old_prev do
          nodes |> Link.put_next(old_prev, first) |> Link.put_prev(first, old_prev)
        else
          nodes
        end

      head = if old_prev, do: timeline.head, else: first

      {:ok, %{timeline | nodes: nodes, seq_map: seq_map, head: head}, notes_with_seq}
    end
  end

  @doc """
  Batch-deletes all `seq_id`s in the range `from_seq..to_seq` (marks tombstones without breaking the chain).

  `from_seq` must precede `to_seq` in the linked list (or be equal to it).
  """
  @spec delete_range(t(), SeqID.t(), SeqID.t()) :: {:ok, t()} | {:error, term()}
  def delete_range(%__MODULE__{} = timeline, from_seq, to_seq) do
    with :ok <- assert_has_node(timeline, from_seq),
         :ok <- assert_has_node(timeline, to_seq) do
      case Link.collect_range(timeline.nodes, from_seq, to_seq) do
        {:ok, seq_ids} ->
          timeline =
            Enum.reduce(seq_ids, timeline, fn sid, acc ->
              %{
                acc
                | seq_map: Map.delete(acc.seq_map, sid),
                  tombstones: MapSet.put(acc.tombstones, sid)
              }
            end)

          {:ok, timeline}

        {:error, _} = err ->
          err
      end
    end
  end

  # ---- Tombstone collection ----

  @doc """
  Collects tombstones that are no longer referenced by any intervention and removes them from the linked list.

  Reference detection uses each intervention's `Anchor.Strategy.referenced_seqs/1`
  (falling back to `NoteTriplet` when strategy is `nil`).

  `extra_refs` is provided to support undo.
  """
  @spec gc(t(), [Zongzi.Intervention.t()], [SeqID.t()]) :: {:ok, t()}
  def gc(%__MODULE__{} = timeline, interventions, extra_refs \\ []) do
    live_refs =
      interventions
      |> Enum.flat_map(fn int ->
        {strategy_mod, _opts} = int.strategy || {Zongzi.Anchor.NoteTriplet, %{}}
        strategy_mod.referenced_seqs(int)
      end)
      |> then(&(&1 ++ extra_refs))
      |> MapSet.new()

    unreachable = MapSet.difference(timeline.tombstones, live_refs)

    timeline =
      Enum.reduce(unreachable, timeline, fn seq, %__MODULE__{} = acc ->
        acc = %__MODULE__{
          acc
          | tombstones: MapSet.delete(acc.tombstones, seq),
            seq_map: Map.delete(acc.seq_map, seq)
        }

        {head, tail, nodes} = Link.unlink({acc.head, acc.tail, acc.nodes}, seq)
        %{acc | head: head, tail: tail, nodes: nodes}
      end)

    {:ok, timeline}
  end

  # ---- Enumerable primitives for Query ----

  @doc "Returns the next `SeqID` after the given one on this timeline."
  @spec node_next(t(), SeqID.t()) :: SeqID.t() | nil
  def node_next(%__MODULE__{nodes: nodes}, seq_id) do
    case Map.fetch(nodes, seq_id) do
      {:ok, {_, next}} -> next
      :error -> nil
    end
  end

  @doc "Returns the previous `SeqID` before the given one on this timeline."
  @spec node_prev(t(), SeqID.t()) :: SeqID.t() | nil
  def node_prev(%__MODULE__{nodes: nodes}, seq_id) do
    case Map.fetch(nodes, seq_id) do
      {:ok, {prev, _}} -> prev
      :error -> nil
    end
  end

  # ---- Helpers ----

  defp unlink(%__MODULE__{} = timeline, op_fn) do
    {hd, tl, nodes} = op_fn.({timeline.head, timeline.tail, timeline.nodes})

    %{timeline | head: hd, tail: tl, nodes: nodes}
  end

  defp assert_has_node(timeline, seq_id) do
    if has_node?(timeline, seq_id), do: :ok, else: {:error, {:not_found, seq_id}}
  end

  defp assert_not_tombstone(%__MODULE__{tombstones: ts}, seq_id) do
    if MapSet.member?(ts, seq_id), do: {:error, {:is_tombstone, seq_id}}, else: :ok
  end
end

defimpl Enumerable, for: Zongzi.Timeline do
  def count(%Zongzi.Timeline{seq_map: seq_map, tombstones: tombstones}) do
    live =
      Enum.reduce(tombstones, map_size(seq_map), fn sid, acc ->
        if Map.has_key?(seq_map, sid), do: acc - 1, else: acc
      end)

    {:ok, live}
  end

  def member?(%Zongzi.Timeline{nodes: nodes, tombstones: tombstones}, seq_id) do
    {:ok, Map.has_key?(nodes, seq_id) and not MapSet.member?(tombstones, seq_id)}
  end

  def reduce(%Zongzi.Timeline{head: nil}, {:cont, acc}, _fun), do: {:done, acc}
  def reduce(%Zongzi.Timeline{head: nil}, {:halt, acc}, _fun), do: {:halted, acc}

  def reduce(%Zongzi.Timeline{head: nil}, {:suspend, acc}, _fun),
    do: {:suspended, acc, &reduce_done/1}

  def reduce(%Zongzi.Timeline{} = tl, acc, fun) do
    do_reduce(tl.nodes, tl.head, tl.tombstones, acc, fun)
  end

  defp do_reduce(_nodes, nil, _ts, {:cont, acc}, _fun), do: {:done, acc}
  defp do_reduce(_nodes, nil, _ts, {:halt, acc}, _fun), do: {:halted, acc}

  defp do_reduce(_nodes, nil, _ts, {:suspend, acc}, _fun),
    do: {:suspended, acc, &reduce_done/1}

  defp do_reduce(_nodes, _seq, _ts, {:done, acc}, _fun), do: {:done, acc}

  defp do_reduce(nodes, seq, ts, {:suspend, acc}, fun) do
    {:suspended, acc, &do_reduce(nodes, seq, ts, &1, fun)}
  end

  defp do_reduce(_nodes, _seq, _ts, {:halt, acc}, _fun), do: {:halted, acc}

  defp do_reduce(nodes, seq, ts, {:cont, acc}, fun) do
    {_, nxt} = Map.fetch!(nodes, seq)

    if MapSet.member?(ts, seq) do
      do_reduce(nodes, nxt, ts, {:cont, acc}, fun)
    else
      case fun.(seq, acc) do
        {:cont, acc2} -> do_reduce(nodes, nxt, ts, {:cont, acc2}, fun)
        {:halt, acc2} -> {:halted, acc2}
        {:suspend, acc2} -> {:suspended, acc2, &do_reduce(nodes, nxt, ts, &1, fun)}
      end
    end
  end

  defp reduce_done({:cont, acc}), do: {:done, acc}
  defp reduce_done({:halt, acc}), do: {:halted, acc}
  defp reduce_done({:suspend, acc}), do: {:suspended, acc, &reduce_done/1}

  def slice(%Zongzi.Timeline{} = tl) do
    {:ok, map_size(tl.seq_map), &do_slice(tl, &1, &2, &3)}
  end

  defp do_slice(tl, start, length, 1) do
    tl
    |> Zongzi.Timeline.to_list()
    |> Enum.reject(&MapSet.member?(tl.tombstones, &1))
    |> Enum.slice(start, length)
  end

  defp do_slice(_tl, _start, _length, _step), do: []
end
