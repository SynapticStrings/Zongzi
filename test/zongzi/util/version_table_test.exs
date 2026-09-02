defmodule Zongzi.Util.VersionTableTest do
  use ExUnit.Case, async: true

  import Zongzi.Util.VersionTable

  describe "at_or_below/2" do
    test "空表返回 nil" do
      assert at_or_below(%{}, 0) == nil
      assert at_or_below(%{}, 114_514) == nil
    end

    test "返回不超过 v 的最新一条记录" do
      # 这里 2, 4 操作没有到这个 table 上面
      # 所以不会要求精确查找
      table = %{2 => :a, 3 => :c, 5 => :e}

      # 顺利命中
      assert at_or_below(table, 3) == {3, :c}

      # 未精确命中返回最近的
      assert at_or_below(table, 4) == {3, :c}

      # 查询版本比所有记录都小则返回 nil
      assert at_or_below(table, 1) == nil
    end
  end

  describe "truncate/2" do
    test "空表返回空" do
      assert truncate(%{}, 5) == %{}
    end

    test "一般会保留所有更新的以及 ≤ 截断值的最新一份" do
      table = %{2 => :a, 3 => :c, 5 => :e, 7 => :g, 9 => :i}
      result = truncate(table, 5)
      assert result == %{5 => :e, 7 => :g, 9 => :i}

      # cut 小于所有版本 → 什么都不裁
      result_all = truncate(table, 1)
      assert table == result_all
    end

    test "截断值大于所有的则仅保留旧纪录中最新的一个" do
      table = %{1 => :a, 3 => :c, 5 => :e}
      result = truncate(table, 10)
      assert result == %{5 => :e}
    end
  end

  describe "截断边界以上的查询永不落空" do
    test "truncate 后， cut 回落查询命中 baseline ，以下返回 nil" do
      table = %{1 => :a, 3 => :c, 5 => :e, 7 => :g, 9 => :i}
      result = truncate(table, 5)

      # baseline 以上
      assert at_or_below(result, 6) == {5, :e}

      # baseline 本体
      assert at_or_below(result, 5) == {5, :e}

      # baseline 以下
      assert at_or_below(result, 4) == nil
      assert at_or_below(result, 1) == nil
    end
  end
end
