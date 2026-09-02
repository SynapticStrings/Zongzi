defmodule Zongzi.Util.VersionTable do
  @moduledoc """
  版本化表原语。
  """

  @type t :: t(any())
  @type t(v) :: %{Tamale.version() => v}

  # at-or-below 查询
  # 本质上是 filter |> max_by -> nil or res
  @spec at_or_below(t(v), Tamale.version()) :: nil | {Tamale.version(), v} when v: any()
  def at_or_below(version_table, version) do
    version_table
    |> Enum.filter(fn {v, _} -> v <= version end)
    |> Enum.max_by(fn {v, _} -> v end, fn -> nil end)
  end

  # truncate 极限保留
  # 保留 > cut 全部 + ≤ cut 最新一份
  @spec truncate(t(v), Tamale.version()) :: t(v) when v: any()
  def truncate(version_table, cut_version) do
    kept = for {v, e} <- version_table, v > cut_version, into: %{}, do: {v, e}

    baseline =
      version_table
      |> Enum.filter(fn {v, _} -> v <= cut_version end)
      |> Enum.max_by(fn {v, _} -> v end, fn -> nil end)

    case baseline do
      nil -> kept
      {v, e} -> Map.put(kept, v, e)
    end
  end
end
