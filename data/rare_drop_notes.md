# 跨系統稀有掉落物（Rare Drops）

> 圖示路徑已預留：把 `<id>.png`（建議 256×256 透明背景）丟到
> `assets/icons/rare/` 就會自動替換 UI 上的色塊，程式不用改。

| id | 名稱 | 產地 | 取得方式 |
| --- | --- | --- | --- |
| `monster_essence` | 魔物精華 | 戰鬥 | 關卡通關機率；Boss 關 ×2.5、掃蕩 ×0.45 |
| `crown_shard` | 史萊姆王冠碎片 | 戰鬥 | Boss 關機率掉落（低機率） |
| `deep_fish_oil` | 深海魚油 | 釣魚 | 大魚、距離越遠機率越高；撒網 ×0.7 |
| `golden_scale` | 黃金魚鱗 | 釣魚 | 同上，機率更低 |
| `salt_crystal` | 鹽晶 | 挖礦 | 炸彈炸到 120m 以下的硬岩石／黑曜石 |
| `magma_core` | 火成岩核心 | 挖礦 | 同上，機率更低 |
| `mutant_fruit` | 變異黃金果實 | 農場 | 收成時機率伴生；作物每 5 級 +5 個百分點 |
| `herb_leaf` | 香草葉 | 農場 | 同上，機率較高 |

數值全部在 `data/rare_drops.json`。

## 用途

- **作物等級**（`data/homestead.json` → `crop_levels`）：只吃金幣＋該作物收成；每 5 級提高稀有伴生率。
- **配方等級突破**（`data/recipes.json` → `recipe_levels.breakthroughs`）：Lv.5/10/15/20 各要一組稀有物＋金幣。
- **史萊姆大突破**（`data/slime_level.json` → `breakthroughs`）：仍走獸肉／皮革＋指定料理，維持「戰鬥是主線」。
