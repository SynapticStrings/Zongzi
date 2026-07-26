defmodule Zongzi.Timeline.Neighborhood do
  @moduledoc """
  A local view of the sequence centered on a focus node.

  The `left` and `right` lists are ordered from nearest to farthest from the focus.
  """

  alias Zongzi.Timeline.SeqID

  @type status :: :active | :merge_tombstone | :delete_tombstone

  @typedoc "Grid distance on the linked list, including or excluding tombstone cells based on Query options."
  @type hops_from_focus :: non_neg_integer()

  @type cell :: %{
          seq_id: SeqID.t(),
          status: status(),
          hops_from_focus: hops_from_focus()
        }

  @type t :: %__MODULE__{
          focus: SeqID.t() | nil,
          focus_status: status() | :missing,
          left: [cell()],
          right: [cell()]
        }

  defstruct focus: nil, focus_status: :missing, left: [], right: []
end
