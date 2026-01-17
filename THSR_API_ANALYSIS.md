# 高鐵訂票 API 分析

## 基本資訊

- **Base URL**: `https://irs.thsrc.com.tw/IMINT/`
- **Session 管理**: 使用 jsessionid (例: `bux1ojCvLZXuf9EhveVkiYaJM1RQ5avE15cdk4mg.omcirsap8`)
- **框架**: Apache Wicket (從 URL 可看出 `wicket:interface`)

## 表單結構 (BookingS1Form)

### Form 基本資訊
- **Form ID**: `BookingS1Form`
- **Method**: POST
- **Action**: `https://irs.thsrc.com.tw/IMINT/;jsessionid=xxx?wicket:interface=:0:BookingS1Form::IFormSubmitListener`

### 主要欄位

#### 1. 車站代碼 (Station Codes)
```
南港: 1
台北: 2
板橋: 3
桃園: 4
新竹: 5
苗栗: 6
台中: 7
彰化: 8
雲林: 9
嘉義: 10
台南: 11
左營: 12
```

#### 2. 表單欄位說明

| 欄位名稱 | 說明 | 範例值 |
|---------|------|--------|
| `BookingS1Form:hf:0` | Hidden field | "" |
| `tripCon:typesoftrip` | 行程類型 | "0" (單程) / "1" (去回程) |
| `trainCon:trainRadioGroup` | 搜尋方式 | "0" (時間/車次皆用) |
| `seatCon:seatRadioGroup` | 座位類型 | "0" (標準) / "1" (商務) |
| `bookingMethod` | 訂票方式 | "radio100" (實際使用) |
| `selectStartStation` | 起站代碼 | "2" (台北) |
| `selectDestinationStation` | 迄站代碼 | "11" (台南) |
| `toTimeInputField` | 出發日期 | "2025/10/08" |
| `toTimeTable` | 出發時間 | "08:00" (時間搜尋時) |
| `toTrainIDInputField` | 車次號碼 | "853" (車次搜尋時) |
| `ticketPanel:rows:0:ticketAmount` | 全票數量 | "1F" |
| `ticketPanel:rows:1:ticketAmount` | 孩童票數量 | "0H" |
| `ticketPanel:rows:2:ticketAmount` | 愛心票數量 | "0W" |
| `ticketPanel:rows:3:ticketAmount` | 敬老票數量 | "0E" |
| `ticketPanel:rows:4:ticketAmount` | 大學生票數量 | "0P" |
| `ticketTypeNum` | 票種摘要 | "1F,0H,0W,0E,0P" |
| `homeCaptcha:securityCode` | 驗證碼 | "RCRG" (圖形驗證碼) |
| `SubmitButton` | 提交按鈕 | "開始查詢" (需 URL encode) |

## 查詢流程

### 1. 初始化 Session
```
GET https://irs.thsrc.com.tw/IMINT/?locale=tw
→ 取得 jsessionid cookie
```

### 2. 查詢車次/時刻表
```
POST https://irs.thsrc.com.tw/IMINT/?wicket:interface=:0:BookingS1Form:1:IFormSubmitListener

Content-Type: application/x-www-form-urlencoded

【實際請求範例 - 車次搜尋】(來自 HAR 分析)
BookingS1Form:hf:0=
tripCon:typesoftrip=0
trainCon:trainRadioGroup=0
seatCon:seatRadioGroup=0
bookingMethod=radio100
selectStartStation=2
selectDestinationStation=11
toTimeInputField=2025/10/08
toTrainIDInputField=853
ticketPanel:rows:0:ticketAmount=1F
ticketPanel:rows:1:ticketAmount=0H
ticketPanel:rows:2:ticketAmount=0W
ticketPanel:rows:3:ticketAmount=0E
ticketPanel:rows:4:ticketAmount=0P
ticketTypeNum=1F,0H,0W,0E,0P
homeCaptcha:securityCode=RCRG
SubmitButton=%E9%96%8B%E5%A7%8B%E6%9F%A5%E8%A9%A2
```

**重要發現**:
- `bookingMethod=radio100` (不是 radio12/radio31)
- `trainCon:trainRadioGroup=0` (車次搜尋時也是 0，不是 1)
- 需要包含 `ticketTypeNum` 欄位，格式為票種摘要
- SubmitButton 需 URL 編碼中文「開始查詢」
- Wicket URL 格式: `?wicket:interface=:0:BookingS1Form:1:IFormSubmitListener`

### 3. 處理回應
POST 提交後會返回 302 重定向到：
```
Location: https://irs.thsrc.com.tw/IMINT/?wicket:interface=:1::
```

這個頁面是 **BookingS3** (個人資料填寫頁面)

**流程說明**：
1. **BookingS1**: 初始搜尋表單 (查詢車次)
2. **BookingS2**: 車次選擇頁面 (如果搜尋特定車次可能跳過)
3. **BookingS3**: 個人資料填寫頁面 (填寫身分證等)
4. **BookingS4**: 確認訂位頁面

### 4. BookingS3 表單提交（個人資料填寫）
```
POST https://irs.thsrc.com.tw/IMINT/?wicket:interface=:3:BookingS3Form:1:IFormSubmitListener

【實際欄位】(來自 HAR 分析)
BookingS3FormSP:hf:0=
diffOver=1
isSPromotion=1
isEarlyBirdRegister=1
passengerCount=1
memberAct=
isGoBackM=
backHome=
TgoError=1
isMustBeCard=1
idInputRadio=0
dummyId=F128566230                    # 身分證字號
dummyPhone=                           # 手機號碼（可選）
email=                                # Email（可選）
TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup=radio47
TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup:memberShipNumber=F128566230
TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup:memberSystemShipCheckBox=on
agree=on                              # 同意條款
```

提交後返回 302 redirect 到 `wicket:interface=:4::`（BookingS4 完成頁面）

### 5. BookingS4 回應（訂位完成）
成功訂位後，回應包含：

**訂位代號提取**：
- HTML 結構: `<p class="pnr-code"><span>03542583</span></p>`
- CSS Selector: `.pnr-code span`
- 格式: 8 位純數字
- 正則表達式: `<p class="pnr-code"><span>(\d{8})</span></p>`

**其他資訊**：
- 取票識別碼（部分遮罩）
- 付款狀態
- 付款期限

## 重要發現

### 1. 驗證碼
- URL: `https://irs.thsrc.com.tw/IMINT/;jsessionid=xxx?wicket:interface=:0:BookingS1Form:homeCaptcha:passCode::IResourceListener`
- 欄位: `homeCaptcha:securityCode`
- **需要 OCR 或人工輸入**

### 2. Session 維護
- 所有請求都需要帶上 jsessionid
- Cookie 會在初次訪問時設定
- 需在每個請求的 URL 或 Cookie 中包含

### 3. Wicket Framework 特性
- 使用動態生成的 URL
- 包含 `wicket:interface` 參數
- Form action 會動態變化

## 刷票邏輯建議

### 方案 1: 車次搜尋 (推薦)
1. 使用者指定車次號碼
2. 定期查詢該車次是否有票
3. 有票時立即訂票

### 方案 2: 時間搜尋
1. 使用者指定時間區間
2. 查詢該時段所有車次
3. 找到符合條件的車次並訂票

## 實作狀態

### ✅ 已完成
1. **表單欄位結構** - 已從 HAR 分析完全確認
2. **BookingS1 查詢表單** - 已實作
3. **BookingS3 個人資料表單** - 已實作
4. **訂位代號提取** - 已實作
5. **驗證碼架構** - 已完成彈性設計
   - ✅ 手動輸入（已實作）
   - 🔄 GPT Vision API（已預留接口）
   - 🔄 OCR 識別（已預留接口）

### ⚠️ 待優化
1. **票況判斷邏輯** - 基本實作，可能需調整
   - 目前判斷：302 redirect 到 `:1::` = 有票
   - 備用判斷：檢查「已額滿」、「無座位」等文字

2. **錯誤處理** - 需加強
   - 驗證碼錯誤重試
   - 網路錯誤處理
   - Session 過期處理

3. **測試與驗證** - 需實際測試
   - 完整訂票流程測試
   - 邊界條件測試
   - 多次重試邏輯

## 下一步

### 開發任務
1. ✅ 完成核心訂票邏輯實作
2. 🔄 整合 GPT Vision API 進行驗證碼識別（可選）
3. 🔄 加強錯誤處理與重試機制
4. 🔄 加入日誌記錄功能

### 測試任務
1. 🔄 使用實際車次進行端到端測試
2. 🔄 測試驗證碼識別準確率
3. 🔄 測試高頻刷票場景
4. 🔄 測試各種錯誤情況

### 優化方向
1. 加入多執行緒/並發查詢
2. 智能調整查詢間隔
3. 加入通知功能（成功時推送）
4. 支援多車次同時監控
