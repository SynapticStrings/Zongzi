defmodule Zongzi.Rebase.VersionTable do
  # 版本化表原语
  # %{version => value} 的通用原语。spans_by_version 与 version_clock 共用；
  # 宿主保持 plain map——**不做成 struct**，Pickle.Track/Workspace 的格式
  # （map 直出）与 load 兼容路径因此零改动。

  # at-or-below 查询
  # @spec at_or_below(t(v), Tamale.version()) :: {Tamale.version(), v} | nil

  # truncate 极限保留
  # @spec truncate(t(v), Tamale.version()) :: t(v)   # 保留 > cut 全部 + ≤ cut 最新一份
end
