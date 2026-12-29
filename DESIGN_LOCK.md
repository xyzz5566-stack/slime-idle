# SlimeIdle｜已驗收設計鎖定 DESIGN_LOCK

Owner 確認日期：2026-12-29（Asia/Taipei）
當前已驗收原始碼：796614ea594785bb9c38e31082120c7fc8534e34
不可移動備份：backup/accepted-zigzag-796614e
配套 Web 成品 SHA-256：ab3c1eb381bb91fcc690e106ea5511c6472223653d7048e570d4b84318125c75。
此文件補充 AGENTS.md §0A／0B；不代表所有功能已完成全面驗收。只鎖定已定案的設計與基準行為，禁止 AI 擅自重新打磨。需要改動時，先由 Owner 確認，再開獨立候選。

## 1. 原型分工與來源

- `亂丟OK.html`：物理、速度、彈性、暈眩及滑行手感的來源。SHA-256：1c10bd8f0c5b407e1a34018b19500eee3c66c8acc7720316428f81b7413331b6。
- `史萊姆拋飛手感測試.html`：彈跳白色殘影、提起形變、拋飛與落地變形/特效的來源。SHA-256：5a533373463bb492b3cd7e88cf651a6ce2b36975fabdcf93b5746338e7e3d9cf。
- 保留遊戲原有藍色史萊姆美術、五官、陰影、觸手拓撲和其他玩法。HTML 原型中背景／UI／綠色主角不是移植目標。
- 原始檔若不在接手者手上，向 Owner 取得，不能憑截圖重新創作物理。初次移植細節見已驗收 SHA 的 docs/SLIME_THROW_INTEGRATION.md；該文件前緣停止的舊描述已由本次核准 Z 字反彈規格覆蓋，其餘未覆蓋部分以原程式與 Owner 已驗收行為為準。

## 2. 手感與物理鎖定

以下是 796614e 的確認常數與行為，單位沿用現有 GDScript；不得把它們當重調參數的起點。

| 項目 | 現有基準 |
|---|---|
| 左右牆彈性 WALL_REST | 0.87（bounce_mult=1 基準） |
| 真正落地彈性 FLOOR_REST | 0.59（bounce_mult=1 基準） |
| 重力 GRAVITY_Z | 1800 px/s² |
| 落地偏折 FLOOR_DEFLECT_DEG | 0°（不隨機偏移） |
| 拋投手指取樣 DRAG_SAMPLE_AGE_MS | 110ms |
| 拋投分量速度上限 MAX_LAUNCH | 2400 |
| 暈眩上限 MAX_STUN | 1.3s |
| 提前暈眩 EARLY_DIZZY_SPEED | 220 |
| 輕/重撞門檻 LIGHT_THRESH/HEAVY_THRESH | 610／1200 |
| 輕/重撞累積暈眩 | 0.35／0.60s |
| 地面滑行 SLIDE_FRICTION | 0.08（原有 pow(0.08, delta)） |
| 上下框反彈 SCREEN_EDGE_REST | 0.75 |
| 上下框高速轉向角 | 20°～35°（相對水平；按畫面速度分量） |
| 上下框轉向門檻 | 法向 50、畫面合速度 220 |
| 天花板額外保留半徑 CEILING_EXTRA_RADIUS | 0.32 R |
| 提起懸垂 GRIP_HANG_STRETCH | 0.12 |
| 提起彎曲 GRIP_BEND_MAX | 0.72 R |
| 彎曲視覺速度基準 GRIP_SPEED_REF | 1200 px/s |
| Grip Mesh 切分 GRIP_MESH_ROWS | 18 |
| 拋飛 MAX_STRETCH / LAND_SQUASH | 0.45／0.42 |
| 彈簧 K／DAMP | 0.18／0.78 |
| 特效固定步長 | 1/60 秒 |

- 手指真正抓住史萊姆，移動時身體自然下垂、跟隨指尖擺動，有 Q 彈慣性；不是手指越往上就無限拉長。向上捏起仍可向上丟。
- 拋出後依原慣性亂彈，接近上框不提前急煞。上下框高速撞擊將部分朝框速度轉為水平，接近垂直時朝較遠側牆，角落朝內。新方向不增加畫面速度或三軸速度，不造成永久彈跳或新增上下框暈眩。
- 保留真正的地面物理、左右牆撞擊暈眩及低速滑停；不能將畫面上下框誤作新的重力/地面碰撞。後期形變逐漸回正，而不是最後一跳持續扁平。
- 物理採 2.5D：地面平面 + 高度。畫面 Y 速度為 vy-vz（受地面邊界限制時按有效分量處理）；既有輸入取樣、縮放、運算順序及偏好設定都保留。
- 拋飛白色半透明拖尾、落地 Q 彈及既有水滴等視覺保留；移除反彈紅圈，不增加多餘環形/常駐藍影。
- 已驗收手感調整不是潛在新功能的授權。地面深度拖曳暫緩；不得用長按、觸控模式切換、底部抓取區等新機制取代目前捏取，除非 Owner 之後同意。

## 3. 程式責任範圍

主要檔案：scripts/ui/SlimeView.gd；必要時核對 scripts/ui/modules/home/page.gd（參數與輸入接點）。
特別保護：_tick_physics、_launch_from_drag、_on_wall_hit、_apply_ceiling、_screen_edge_fast、_redirect_screen_edge、_throw_land、_tick_throw_fx、_tick_grip_fx、_prepare_grip_render、_grip_warp_point、_draw_grip_texture、_draw_throw_trail、_draw_throw_drops。
保留目前網格與畫圖安全機制；不可增加不合法的 polygon（歷史曾有 Invalid polygon data / triangulation failed），禁止藉隱藏錯誤或關閉 Console 使其看似修復。
不要調整原有手感儲存偏好 key、玩家存檔格式、其他模組或重構無關程式。
新任務若與鎖定內容無關，不應修改上述檔案／函式。若確實需要，先提出 AGENTS.md §0A 四點、可回退的局部方案與風險，再等 Owner 核准。

## 4. 解鎖與驗收流程

1. 記錄 Owner 明確要求的改動、欲保留的既有行為、隱性假設及風險。
2. 讀取原型與已驗 SHA 的關聯函式，不隨意掃整個專案。以相同輸入／角度／速度／時序比較。
3. 在獨立候選分支改必要接點；數學/靜態檢查先行，需匯出才做一次雲端候選建置。
4. 手機及桌面確認：慢速放手、向上捏起與懸垂、急轉甩動、水平與垂直大力拋投、左右與上下框及角落、連續碰撞、落地回正、暈眩滑行、特效歸零、待機 Console、相關功能分頁與獨立存檔。
5. 只記錄實際驗證過的項目；Actions 成功不是手機驗收。796614e 已獲 Owner 實玩手感確認；完整跨機型／存檔／功能回歸仍未驗，舊 headless 退出警告仍在。
6. 新版實玩驗收通過後，再經 Owner 授權更新鎖定文件及回退點，保留前一 SHA 與對應 Web 成品。未驗或未授權不更新正式版。
