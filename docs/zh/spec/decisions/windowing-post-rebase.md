# Windowing：结构 rebase 之后的瞬态闭包

**Status**: Accepted  
**In-tree**: `Windowing.*`、`Engine`  
**Related**: [transient-render-closure.md](transient-render-closure.md), [anchor-operate-orthogonality.md](anchor-operate-orthogonality.md)

## 一句话

```text
Timeline  = 「谁和谁是邻居」（持久指称）
Segment     = 「这一锅 [start,end) + seq_ids」（瞬态批处理）
```

## 契约

```elixir
@callback Windowing.Strategy.window(Context.t()) ::
  {:ok, Context.t()} | {:error, term()}

# Segment: 半开 [start_tick, end_tick) + seq_ids，最终取 Context.current_segments
# Context: timeline + notes_by_seq + 可选 time_sig/tempo/interventions/opts
```

- `Windowing.run_stages(ctx, [RestSplit3Beats, ...])` 串行调用策略模块，前一策略产出的 `Context` 传入下一策略；与 plug 管道的唯一区别是不走 atom 分发。  
- intervention 是否撑窗由各 Strategy 实现自行判断；`RestSplit3Beats` 不区分 channel，所有返回合法 scope 的 intervention 均并入。  
- 默认策略 `RestSplit3Beats`：空 **≥ 3 拍** 才切开；**1 拍归前、2 拍归后**；更长空隙中间死区。  
- `WholeTrack`：单一切片（无 phrase cache 引擎友好）。  

## 管道（硬）

```text
edit → Timeline → Anchor.rebase_all/4
  → Windowing.run_stages(survived interventions context)
  → Engine.check →（可选）render
  → 可选 Timeline.gc
```

`Anchor.Context.seq_to_window` 在 rebase 时若存在，仅为**上一轮**启发式。

## Engine（与分窗正交）

```elixir
@callback check(%{required(:segments) => [Segment.t()], ...})
@callback render(%{
             required(:request) => %{required(:segments) => [Segment.t()], ...},
             required(:artifact) => check_artifact(),
             required(:fingerprint) => term()
           })  # optional
```

无 whole/partial 分回调：整轨 = `WholeTrack` → 通常一个 `Segment`。  
check 轻；render 重。artifact 分层。`Segment` 是新瞬态闭包，不是历史持久短语实体。


## 边界归属

pad/scope 打穿邻片 → Caller/引擎选型，见 [boundary-ownership-open.md](boundary-ownership-open.md)。

## 非目标

协同编辑；frame 增量；持久 phrase 实体；冻结全部 channel 的 scope 数值。
