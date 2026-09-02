defmodule Zongzi.Timeline.TempoTest do
  use ExUnit.Case, async: true

  alias Zongzi.Timeline.{Tempo, TempoMap}

  describe "cast_bpm/1" do
    test "accepts integer bpm" do
      assert Tempo.cast_bpm(120) == {:ok, 120_000}
    end

    test "rationalizes float bpm to milli-bpm" do
      assert Tempo.cast_bpm(120.5) == {:ok, 120_500}
      assert Tempo.cast_bpm(87.25) == {:ok, 87_250}
    end

    test "accepts {num, den} rationals" do
      assert Tempo.cast_bpm({241, 2}) == {:ok, 120_500}
    end

    test "rejects non-positive and non-numeric bpm" do
      assert {:error, {:invalid_bpm, 0}} = Tempo.cast_bpm(0)
      assert {:error, {:invalid_bpm, -3}} = Tempo.cast_bpm(-3)
      assert Tempo.cast_bpm(0.0) == {:error, {:invalid_bpm, 0.0}}
      assert {:error, {:invalid_bpm, "fast"}} = Tempo.cast_bpm("fast")
      assert {:error, {:invalid_bpm, nil}} = Tempo.cast_bpm(nil)
    end
  end

  describe "TempoMap.compile/2" do
    test "builds from a single tempo event" do
      events = [{0, %{bpm: 120}}]
      assert {:ok, tm} = TempoMap.compile(events, tpqn: 480)
      assert tuple_size(tm.segments) == 1
      assert tm.tpqn == 480
    end

    test "rejects empty events" do
      assert TempoMap.compile([]) == {:error, :empty_tempo_events}
      assert TempoMap.compile({[], :dynamic_tick}) == {:error, :empty_tempo_events}
    end

    test "rejects first event not at tick 0" do
      events = [{480, %{bpm: 120}}]
      assert {:error, {:first_tempo_event_must_start_at_zero, 480}} = TempoMap.compile(events)
    end

    test "rejects duplicate tempo event ticks" do
      events = [{0, %{bpm: 120}}, {0, %{bpm: 140}}]
      assert TempoMap.compile(events) == {:error, :duplicate_tempo_event_ticks}
    end

    test "rejects invalid bpm" do
      events = [{0, %{bpm: -10}}]
      assert {:error, {:bpm_is_negative, -10}} = TempoMap.compile(events)
    end
  end

  describe "TempoMap.tick_to_sec/2" do
    setup do
      {:ok, tm} = TempoMap.compile([{0, %{bpm: 120}}], tpqn: 480)
      {:ok, tm: tm}
    end

    test "tick 0 is 0 seconds", %{tm: tm} do
      assert TempoMap.tick_to_sec(tm, 0) == 0.0
    end

    test "480 ticks at 120 BPM is 0.5 seconds", %{tm: tm} do
      assert_in_delta TempoMap.tick_to_sec(tm, 480), 0.5, 0.000_001
    end
  end

  describe "TempoMap with multiple tempo changes" do
    setup do
      events = [
        {0, %{bpm: 120}},
        {1920, %{bpm: 60}}
      ]

      {:ok, tm} = TempoMap.compile(events, tpqn: 480)
      {:ok, tm: tm}
    end

    test "first section duration", %{tm: tm} do
      assert_in_delta TempoMap.tick_to_sec(tm, 1920), 2.0, 0.000_001
    end

    test "total duration across boundary", %{tm: tm} do
      # 2.0 sec + 4.0 sec
      assert_in_delta TempoMap.tick_to_sec(tm, 3840), 6.0, 0.000_001
    end

    test "sec_to_tick then tick_to_sec round-trips", %{tm: tm} do
      tick = TempoMap.sec_to_tick(tm, 3.5)
      sec = TempoMap.tick_to_sec(tm, tick)
      assert_in_delta sec, 3.5, 0.000_001
    end
  end

  describe "TempoMap.duration_sec/3" do
    setup do
      events = [
        {0, %{bpm: 120}},
        {1920, %{bpm: 60}}
      ]

      {:ok, tm} = TempoMap.compile(events, tpqn: 480)
      {:ok, tm: tm}
    end

    test "returns 0.0 for zero-width and reversed ranges", %{tm: tm} do
      assert TempoMap.duration_sec(tm, 480, 480) == 0.0
      assert TempoMap.duration_sec(tm, 960, 480) == 0.0
    end

    test "elapsed time within a single segment", %{tm: tm} do
      assert_in_delta TempoMap.duration_sec(tm, 0, 480), 0.5, 0.000_001
      assert_in_delta TempoMap.duration_sec(tm, 480, 960), 0.5, 0.000_001
    end

    test "elapsed time across a tempo boundary", %{tm: tm} do
      # 960→1920 at 120 BPM = 1.0 sec; 1920→2880 at 60 BPM = 2.0 sec
      assert_in_delta TempoMap.duration_sec(tm, 960, 2880), 3.0, 0.000_001
    end
  end

  describe "TempoMap.slice/3" do
    setup do
      events = [
        {0, %{bpm: 120}},
        {1920, %{bpm: 60}}
      ]

      {:ok, tm} = TempoMap.compile(events, tpqn: 480)
      {:ok, tm: tm}
    end

    test "returns [] for zero-width ranges", %{tm: tm} do
      assert TempoMap.slice(tm, 100, 100) == []
    end

    test "returns segments overlapping the requested range", %{tm: tm} do
      assert [%{start_pos: 0}, %{start_pos: 1920}] = TempoMap.slice(tm, 0, 3840)
    end
  end

  describe "TempoMap with dynamic end" do
    test "supports open-ended last segment" do
      events = [{0, %{bpm: 120}}]
      {:ok, tm} = TempoMap.compile({events, :dynamic_tick}, tpqn: 480)
      assert_in_delta TempoMap.tick_to_sec(tm, 480), 0.5, 0.000_001
    end
  end
end
