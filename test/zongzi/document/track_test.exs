defmodule Zongzi.Document.TrackTest do
  use ExUnit.Case, async: true

  alias Zongzi.Document.Track

  describe "new/2" do
    test "Happy path" do
      # Both id and type valid
      assert match?({:ok, _}, Track.new("Foo", :vocal))
    end

    test "invalid_test" do
      assert match?({:error, _}, Track.new(0, :vocal))

      assert match?({:error, _}, Track.new("IDValid", :Vocal))
    end
  end

  defp vocal_track_with_notes do
    %Track{
      id: "t1",
      type: :vocal,
      space: Tamale.Space.new!(["n1", "n2", "n3"]),
      spans: %{"n1" => {0, 480}, "n2" => {480, 960}, "n3" => {960, 1200}},
      elements: %{"n1" => :note_a, "n2" => :note_b, "n3" => :note_c}
    }
  end

  describe "插入元素" do
    test "空轨道" do
      {:ok, null_track} = Track.new("Foo", :vocal)
      assert Track.ordered_ids(null_track) |> length() == 0

      {:ok, track} = Track.insert(null_track, "Element0", %{foo: :bar}, {0, 114_514}, :head)
      assert Track.element_of(track, "Element0") == {:ok, %{foo: :bar}}
    end

    test "一般意义的插入" do
      tri_notes = vocal_track_with_notes()

      {:ok, track} = Track.insert(tri_notes, "n4", :note_d, {1201, 1300}, "n3")
      assert Track.ordered_ids(track) == ["n1", "n2", "n3", "n4"]
    end

    test "可以贴边" do
      tri_notes = vocal_track_with_notes()

      # 和 n3 的右边界一样
      # 但 zongzi 遵循左闭右开的规律
      # 所以是 ok 的
      {:ok, track} = Track.insert(tri_notes, "n4", :note_d, {1200, 1300}, "n3")
      assert Track.ordered_ids(track) == ["n1", "n2", "n3", "n4"]
    end

    test "Vocal 轨重叠不行" do
      tri_notes = vocal_track_with_notes()

      {:error, reason} = Track.insert(tri_notes, "n4", :note_d, {1188, 1300}, "n3")
      assert {:vocal_overlap_rejected, {1188, 1300}, "n3"} = reason
    end

    test "audio 可以" do
      # 这不是规范做法，单纯为了省事
      tri_notes = %{vocal_track_with_notes() | type: :audio}

      assert {:ok, _track} = Track.insert(tri_notes, "n4", :note_d, {1188, 1300}, "n3")
    end

    test "对 span 有要求" do
      {:ok, null_track} = Track.new("Foo", :vocal)

      assert {:error, {:invalid_span, {5, 3}}} =
               Track.insert(null_track, "1", :note_1, {5, 3}, :head)

      assert {:error, {:invalid_span, {-3, 5}}} =
               Track.insert(null_track, "1", :note_1, {-3, 5}, :head)
    end

    test "重复 ID" do
      tri_notes = vocal_track_with_notes()

      assert {:error, {:duplicate_id, "n2"}} =
               Track.insert(tri_notes, "n2", :note_d, {1200, 1300}, "n1")
    end

    test "插入位置找不到" do
      # after id 对不上
      tri_notes = vocal_track_with_notes()

      assert {:error, {:unknown_id, "note_1"}} =
               Track.insert(tri_notes, "n5", :note_d, {1200, 1300}, "note_1")
    end
  end

  describe "删除元素" do
    test "正常路径" do
      tri_notes = vocal_track_with_notes()

      {:ok, track} = Track.delete(tri_notes, "n2")
      assert Track.ordered_ids(track) == ~w(n1 n3)
      refute Map.has_key?(track.spans, "n2")
      refute Map.has_key?(track.elements, "n2")
    end

    test "ID 不存在" do
      tri_notes = vocal_track_with_notes()

      assert {:error, {:unknown_id, "n4"}} = Track.delete(tri_notes, "n4")
    end
  end
end
