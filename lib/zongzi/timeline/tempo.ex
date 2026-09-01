defmodule Zongzi.Timeline.Tempo do
  @moduledoc """
  Tempo conversion utilities.

  The tempo map only supports constant-BPM (step) segments. A segment is a
  plain map `%{start_tick, end_tick, bpm}`; there is no behaviour or event
  wrapper to dispatch on.
  """

  alias Zongzi.Timeline.Tick
  import Tick

  @typedoc "Physical time in seconds."
  @type physical_time :: float()

  @typedoc "Beats per minute as a domain number."
  @type bpm :: number()

  @typedoc "BPM stored as milli-BPM integer."
  @type milli_bpm :: pos_integer()

  @typedoc "A constant-BPM tempo segment."
  @type segment :: %{
          start_tick: Tick.numeric_tick(),
          end_tick: Tick.t(),
          bpm: bpm()
        }

  @typedoc "A tempo event: tick position plus a constant-BPM payload."
  @type event :: {Tick.numeric_tick(), %{bpm: bpm()}}
  @type events :: [event()] | {[event()], last :: Tick.t()}

  @spec build_segment(Tick.numeric_tick(), Tick.t(), %{bpm: bpm()}) ::
          {:ok, segment()} | {:error, term()}
  def build_segment(_, _, %{bpm: bpm}) when not is_number(bpm),
    do: {:error, {:invalid_bpm, bpm}}

  def build_segment(_, _, %{bpm: bpm}) when bpm <= 0,
    do: {:error, {:bpm_is_negative, bpm}}

  def build_segment(start_tick, end_tick, %{bpm: bpm}),
    do: {:ok, %{start_tick: start_tick, end_tick: end_tick, bpm: bpm}}

  def build_segment(_, _, invalid_context),
    do: {:error, {:invalid_tempo_context, invalid_context}}

  @spec duration_sec(segment(), pos_integer()) :: physical_time() | :infinity
  def duration_sec(%{end_tick: end_tick}, _tpqn) when is_dynamic_tick(end_tick),
    do: :infinity

  def duration_sec(seg, tpqn),
    do: tick_to_sec(seg, seg.end_tick - seg.start_tick, tpqn)

  @spec tick_to_sec(segment(), Tick.numeric_tick(), pos_integer()) :: physical_time()
  def tick_to_sec(%{bpm: bpm}, ticks, tpqn) do
    sec_per_quarter = 60.0 / bpm
    ticks * (sec_per_quarter / tpqn)
  end

  @spec sec_to_tick(segment(), physical_time(), pos_integer()) :: Tick.numeric_tick()
  def sec_to_tick(%{bpm: bpm}, offset_sec, tpqn) do
    round(offset_sec * (tpqn * bpm / 60))
  end

  @doc """
  Normalize a bpm value into exact milli-bpm integer storage (`120.5` → `120_500`).

  This is the adapter-layer rationalization point (design doc §4/§6): bpm
  enters as a domain number and is stored as an exact integer, so tempo
  elements stay digestable (`Tamale.Digest` rejects floats) and no float
  dust crosses the kernel. Accepts positive integers, finite floats, and
  `{num, den}` rationals. The input is **bpm**, not milli-bpm; the ×1000
  rounding is the single defined rounding point.
  """
  @spec cast_bpm(term()) :: {:ok, milli_bpm()} | {:error, {:invalid_bpm, term()}}
  def cast_bpm(bpm) when is_integer(bpm) and bpm > 0, do: {:ok, bpm * 1000}

  def cast_bpm(bpm) when is_float(bpm) and bpm > 0 do
    milli = round(bpm * 1000)
    if milli > 0, do: {:ok, milli}, else: {:error, {:invalid_bpm, bpm}}
  end

  def cast_bpm({num, den}) when is_integer(num) and is_integer(den) and num > 0 and den > 0 do
    milli = round(num * 1000 / den)
    if milli > 0, do: {:ok, milli}, else: {:error, {:invalid_bpm, {num, den}}}
  end

  def cast_bpm(other), do: {:error, {:invalid_bpm, other}}
end
