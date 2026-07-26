defmodule Zongzi.Timeline.SeqID do
  @moduledoc """
  A module used only for recording IDs of the relationships between note sequences.

  Inspired by Sequence CRDT position identifiers, with the following properties:

  - Never changes and never reused since create, even if the associated note is
    split, merged, or dragged, the `SeqID` remains the same.
  - Guarantees a total order(monotonically increasing) on the Timeline.
  - No descendant relationships. Child notes created by split receive new `SeqID`s;
    parent-child relationships are maintained by the upper layer (`Timeline`).

  > **Note**
  >
  > This is different from the user-visible `Note.id` such as `"Note_abc123"`.
  > A `SeqID` has a longer lifecycle: after its note is deleted, the `Note.id`
  > may be recycled/replaced, but the `SeqID` becomes a tombstone and stays on the Timeline,
  > so interventions anchored to it remain valid.
  >
  > In addition, a `SeqID` only provides stable identity and allocation order;
  > the actual order in the score is determined by the Timeline linked list.

  ## Usage

  - Identifier for nodes in `Zongzi.Timeline`
  - Anchor target for intervention anchors
  - Tombstone for deleted notes
  """

  @typedoc "SeqID is a monotonically increasing positive integer."
  @type t :: pos_integer()
end
