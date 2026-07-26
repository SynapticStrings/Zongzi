defmodule Zongzi.Windowing.Strategy do
  @moduledoc """
  分窗策略行为声明，类似于 plug 管道。

  ## 约束

  - 只读 `Context`；不得改 Timeline
  - 不得做 `Declaration.resolve`（语义层）
  - 不得分配持久 window/slice id
  - intervention 按 `channel` pattern match 决定是否撑窗（见各实现 moduledoc）
  """

  alias Zongzi.Windowing.Context

  @callback window(Context.t()) :: {:ok, Context.t()} | {:error, term()}
end
