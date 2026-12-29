# SlimeIdle｜共同開發交接（唯一現況記錄）

更新：2026-12-29 Asia/Taipei。Owner 已同意建立此交接機制。
固定位置：`origin/handoff/slimeidle:HANDOFF.md`；設計鎖：同分支 `DESIGN_LOCK.md`。
本分支僅維護文件，不作遊戲程式開發基準、不合併到正式分支、不觸發 Web 建置。
`AGENTS.md` 為專案開發規範；開工同時讀目前原始碼分支的 AGENTS.md、此文件及 DESIGN_LOCK.md。
記錄是可核對的快照，不代表遠端 HEAD 永遠不變。

## 最近已知狀態
| 項目 | SHA／位置 | 狀態 |
|---|---|---|
| 正式原始碼 main | ed6118ace791d6eecab746fedc415cab34c0e8cc | 未更新 |
| 正式 Web gh-pages | 3d4e056dd36a531e5b67b2a610adebaec896cd66 | 未更新 |
| 最新已驗收候選原始碼 | 796614ea594785bb9c38e31082120c7fc8534e34 | Owner 實際試玩，無新問題回報 |
| 候選分支 | candidate/slime-throw-integration | 同上 SHA |
| 不可移動的備份 | backup/accepted-zigzag-796614e | 同上 SHA |
| 對應 Web 成品 | Actions run 52522306839 / artifact 18145995073 | 原始 ZIP 已保留 |
| 狀態 | 待正式部署授權 | 尚未正式上線 |
| CLAW 本機 | 已核對（2026-12-29, handoff/slimeidle 6f47d90） | 工作樹乾淨、無 stash；origin 各基準 SHA 與本文件相符；`AGENTS.md` 與 796614e 版本 sha256 相同（764c499e…）。未改任何程式。 |

正式網址：https://xyzz5566-stack.github.io/slime-idle/
獨立測試站：796614e 專用（Owner 持有測試網址；需要時向 Owner 取得）。
Actions：https://github.com/xyzz5566-stack/slime-idle/actions/runs/52522306839
原始成品：SlimeIdle_796614e_Accepted_Web.zip（25,904,079 bytes；另存 Owner ChatGPT Library）
SHA-256：ab3c1eb381bb91fcc690e106ea5511c6472223653d7048e570d4b84318125c75
持久備份：Owner 的私人已儲存檔案中；CLAW 無法直接存取時請 Owner 提供原始 ZIP，不可重新匯出代替。
Actions artifact 有期限；不可只依賴它。測試站包裝器分段提供 WASM、合併後與原檔逐位元組相同；正式部署應採原始 ZIP，不採測試站包裝器。
原本的四個正式與事故備份、accepted-throw/accepted-grip 備份皆不得刪除、移動、覆寫。

## 分工與開工流程
- Owner：決定需求／方向、實玩驗收、確認是否正式上線。
- ChatGPT：方案設計、重大物理／跨模組架構、疑難排解、差異審查與交接。
- CLAW：日常小範圍實作、素材／UI／數值、必要的候選建置、提交與交接更新。
- 同一功能同時只有一方持有實作權。切換 AI 前先提交或保全工作、更新本文件，禁止兩方平行改同一檔案。
- 不靠聊天記憶，不假設 ChatGPT 或 CLAW 可讀取另一方本機與對話；任何一方接手先唯讀核對。

在 SlimeIdle 專案目錄執行（不改工作樹）：
```sh
git status --short
git branch --show-current
git log -3 --oneline
git fetch origin
git show origin/handoff/slimeidle:HANDOFF.md
git show origin/handoff/slimeidle:DESIGN_LOCK.md
git show 796614ea594785bb9c38e31082120c7fc8534e34:AGENTS.md
git rev-parse origin/main origin/gh-pages origin/candidate/slime-throw-integration origin/backup/accepted-zigzag-796614e
```
若有未提交檔案、stash、分歧或基準不符，先保全並回報；不得 reset --hard、clean -fd、強推、git add -A。
當 Owner 指派新功能，依當時本文件所載且查證過的最近驗收 SHA 建立獨立候選分支；目前是 796614e。不要從舊 main 或 handoff 分支開始實作。僅接手／同步文件時不要自行變更程式、工作流或部署。
目前 candidate-web.yml 只對 candidate/slime-throw-integration 的 push 建置，不會因 handoff 分支純文件 push 建置。未來新增其他候選分支需先核對建置途徑，不可自行啟動 Godot 或改 CI 規則；一個必要候選建置即可。

## 驗收證據與待確認
- 已驗：Owner 手機實際試玩 Z 字反彈，回報目前挑不出毛病；數學角度與速度上限檢查 468 組；雲端 import、headless 啟動、Web export 成功且未見腳本解析錯誤；全部 11 個 Web 檔案位元組校驗一致。
- 已知警告：headless 退出仍有 14 CanvasItem RIDs / ObjectDB instances leaked；tests 內另一 project.godot 被略過；Actions Node.js 舊版/棄用警告。保留日誌，非宣稱零錯誤。
- 未驗：完整功能與全套測試、不同手機/瀏覽器、長時間待機 Console、正式舊玩家資料相容與正式站驗證。正式站存檔不得清除或改寫。
- 結論：796614e 是已驗收的手感候選基準，並非已完成全面驗收或已發布正式版。

## 當前待辦
1. CLAW 唯讀核對本機狀態及上述分支，回覆同步結果。
2. 等 Owner 明確授權後，確認正式 Web/原始碼回退點及既有存檔保護，再以完全相同、已校驗的成品部署；不重新匯出，不以 CI 成功當成實玩驗收。文件更新不等於發布授權。
3. 地面深度拖曳暫緩：不干擾已驗收捏取/拋飛。只有未來有必要且 Owner 確認方案才啟動新候選。
4. 其他功能等待 Owner 指派，禁止自行擴充。

## 每次交接必寫（更新上方現況欄位；保留重要歷史）
- 日期 / 本輪負責 AI / Owner 已授權範圍 / 目前任務（無任務則填「等待 Owner」）。
- 正式與候選分支 HEAD / 最近已驗收 SHA / 備份 ref / 實作 commit / 成品位置及 SHA-256。
- 修改檔案與原因 / 已完成 / 未完成 / 已驗證（實玩、CI、數學或靜態分開） / 警告與未驗。
- 待辦下一步與接手者 / 未提交工作是否已保全 / 是否需 Owner 確認。
- 更新交接文件前先 fetch 並核對 remote handoff HEAD；只提交明確文件到 handoff/slimeidle，拒絕衝突或不確定寫入，不 force-push。不要在 handoff 文件 commit 上建遊戲，不把它當 Web 成品來源 SHA。
- 純文件更新不用建置；更新 DESIGN_LOCK.md 需 Owner 核准且寫清證據與新基準。舊備份不可移動。
- 同一問題連續兩次修復失敗，停止盲試，提交證據及替代方向給 Owner 決策。

本輪：ChatGPT 建立交接文件；最新驗收手感已記錄；等待 CLAW 核對與 Owner 上線授權。沒有新的功能任務。

## CLAW 核對紀錄（2026-12-29, 第一輪）
- 本輪負責 AI：CLAW。Owner 已授權範圍：只同步 GitHub、唯讀讀取 HANDOFF.md／DESIGN_LOCK.md／AGENTS.md、回報同步結果；不含任何程式或部署改動。
- 目前任務：等待 Owner 指派；無新功能。
- 同步結果（全部為 fetch 後實測）：`origin/main`=ed6118a、`origin/gh-pages`=3d4e056、`origin/candidate/slime-throw-integration`=796614e、`origin/backup/accepted-zigzag-796614e`=796614e、`origin/handoff/slimeidle`=6f47d90，皆與上方「最近已知狀態」一致。
- 本機已切到 `handoff/slimeidle` 追蹤 origin，`git status --short` 空、`git stash list` 空；未 push 任何分支，未動 main／gh-pages／candidate。
- 修改檔案與原因：僅 HANDOFF.md（記錄本次核對），commit = 見本檔案最新一筆；無遊戲程式、無 CI、無建置。
- 已驗證（靜態）：git ref／SHA 核對、AGENTS.md 與 796614ea594785bb9c38e31082120c7fc8534e34 位元組相同（sha256 764c499ebd69e718a3ba6a2c92563d662c93fb8188a611b930f251262d46743f）。
- 未驗證：未實玩、未跑 Godot／測試／匯出（依規範容器禁止）；未取得 796614e Web 成品原始 ZIP 與測試站，故未做成品 SHA-256 比對。
- 待辦下一步：仍等 Owner 明確授權才談正式部署；CLAW 目前等待指派。未提交工作：無（本文件 commit 除外）。
